// Threads belong to an account. Every query names the user, and someone else's
// thread answers exactly like one that does not exist.
import { createHash, randomUUID } from "node:crypto";
import { and, asc, count, desc, eq, gt, isNotNull, isNull, lt, or, sql } from "drizzle-orm";
import { Hono } from "hono";
import { db } from "../db/index.js";
import { count as metric, log, record as histogram } from "../telemetry/otel.js";
import { image, message, run, thread } from "../db/agent-schema.js";
import { toProviderMicroUSD, toUserMicroUSD } from "../billing/money.js";
import { fail } from "./auth.js";
import { config, findModel } from "./config.js";
import { eachBlock, isReference } from "./images.js";
import { generateTitle } from "./titles.js";

export const limits = { threads: 500, messages: 2000, messageBytes: 2 * 1024 * 1024, imageBytes: 8 * 1024 * 1024 };
export const leaseSeconds = 90;

const outcomes = new Set([
  "finished",
  "unverified",
  "awaiting_user",
  "cancelled",
  "limit",
  "error",
  "interrupted",
]);
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const thinkingLevels = new Set(["off", "standard", "deep"]);

export const threads = new Hono();
const notFound = (c) => fail(c, 404, "not_found", "No such thread.");
const invalid = (c, text) => fail(c, 400, "invalid_request_error", text);
const json = (c) => c.req.json().catch(() => ({}));

async function owned(c, id = c.req.param("id"), tx = db, lock = false) {
  const query = tx
    .select()
    .from(thread)
    .where(and(eq(thread.id, id), eq(thread.userId, c.get("userId"))));
  const [row] = await (lock ? query.for("update") : query);
  return row;
}

const leaseIsLive = (row) => row.runState === "running" && row.runLeaseExpiresAt > new Date();

/** The thread as the app sees it. */
function view(row) {
  const live = leaseIsLive(row);
  // A run that stopped checking in was interrupted.
  const interrupted = row.runState === "running" && !live;
  return {
    id: row.id,
    title: row.title,
    title_source: row.titleSource,
    model: row.model,
    thinking_level: row.thinkingLevel,
    created_at: row.createdAt,
    updated_at: row.updatedAt,
    archived: row.archivedAt !== null,
    pinned: row.pinned,
    project_ref: row.projectRef,
    version: row.version,
    run_state: interrupted ? "idle" : row.runState,
    run_id: live ? row.runId : null,
    run_device_id: live ? row.runDeviceId : null,
    run_device_name: live ? row.runDeviceName : null,
    pending_tool_use_id: row.pendingToolUseId,
    last_outcome: interrupted ? "interrupted" : row.lastOutcome,
    message_count: row.lastSeq,
    last_seq: row.lastSeq,
    snippet: row.snippet,
    usage_totals: {
      input: row.inputTokens,
      output: row.outputTokens,
      cache_read: row.cacheReadTokens,
      cache_write: row.cacheWriteTokens,
      cost_micro_usd: toUserMicroUSD(row.costMicroUSD),
    },
  };
}

const messageView = (row) => ({
  seq: row.seq,
  client_msg_id: row.clientMsgId,
  role: row.role,
  kind: row.kind,
  content: row.content,
  incomplete: row.incomplete,
  model: row.model,
  usage: row.usage,
  run_id: row.runId,
  created_at: row.createdAt,
});

threads.post("/", async (c) => {
  const body = await json(c);
  const userId = c.get("userId");
  if (!uuid.test(body.id || "")) return invalid(c, "`id` must be a UUID.");
  if (!findModel(body.model)) return invalid(c, "That model is not available.");
  const level = body.thinking_level || "standard";
  if (!thinkingLevels.has(level)) return invalid(c, "Unknown thinking level.");

  const [existing] = await db.select().from(thread).where(eq(thread.id, body.id));
  if (existing) return existing.userId === userId ? c.json(view(existing)) : notFound(c);

  const [{ total }] = await db
    .select({ total: count() })
    .from(thread)
    .where(and(eq(thread.userId, userId), isNull(thread.archivedAt)));
  if (total >= limits.threads) {
    return fail(c, 409, "thread_limit", "Archive or delete some conversations first.");
  }
  await db
    .insert(thread)
    .values({
      id: body.id,
      userId,
      model: body.model,
      thinkingLevel: level,
      title: typeof body.title === "string" ? body.title.slice(0, 200) : null,
      projectRef: body.project_ref ?? null,
      // Set here, to the millisecond, as a list cursor can say it.
      updatedAt: new Date(),
    })
    .onConflictDoNothing();
  metric("scadifier.threads.created", 1, { "gen_ai.request.model": body.model });
  const row = await owned(c, body.id);
  return row ? c.json(view(row), 201) : notFound(c);
});

threads.get("/", async (c) => {
  const limit = Math.min(Math.max(Number(c.req.query("limit")) || 30, 1), 100);
  const search = (c.req.query("q") || "").trim();
  const archived = c.req.query("state") === "archived";
  const [time, id] = (c.req.query("cursor") || "").split("|");
  const conditions = [
    eq(thread.userId, c.get("userId")),
    archived ? isNotNull(thread.archivedAt) : isNull(thread.archivedAt),
  ];
  if (id && !Number.isNaN(Date.parse(time))) {
    const at = new Date(time);
    conditions.push(or(lt(thread.updatedAt, at), and(eq(thread.updatedAt, at), lt(thread.id, id))));
  }
  if (search) {
    const pattern = `%${search.replace(/[\\%_]/g, "\\$&")}%`;
    conditions.push(
      or(
        sql`${thread.title} ilike ${pattern}`,
        sql`exists (select 1 from ${message} where ${message.threadId} = ${thread.id}
          and to_tsvector('english', ${message.searchText}) @@ websearch_to_tsquery('english', ${search}))`,
      ),
    );
  }
  const rows = await db
    .select()
    .from(thread)
    .where(and(...conditions))
    .orderBy(desc(thread.updatedAt), desc(thread.id))
    .limit(limit + 1);
  const page = rows.slice(0, limit);
  const last = page.at(-1);
  return c.json({
    threads: page.map(view),
    next_cursor: rows.length > limit ? `${last.updatedAt.toISOString()}|${last.id}` : null,
  });
});

threads.get("/:id", async (c) => {
  const row = await owned(c);
  if (!row) return notFound(c);
  const after = Number(c.req.query("after_seq")) || 0;
  const limit = Math.min(Math.max(Number(c.req.query("limit")) || 200, 1), 500);
  const rows = await db
    .select()
    .from(message)
    .where(and(eq(message.threadId, row.id), gt(message.seq, after)))
    .orderBy(asc(message.seq))
    .limit(limit + 1);
  return c.json({
    thread: view(row),
    messages: rows.slice(0, limit).map(messageView),
    has_more: rows.length > limit,
  });
});

threads.patch("/:id", async (c) => {
  const body = await json(c);
  const row = await owned(c);
  if (!row) return notFound(c);
  const changes = {};
  if (typeof body.title === "string" && body.title.trim()) {
    changes.title = body.title.trim().slice(0, 200);
    changes.titleSource = "user";
  }
  if (typeof body.archived === "boolean") changes.archivedAt = body.archived ? new Date() : null;
  if (typeof body.pinned === "boolean") changes.pinned = body.pinned;
  if (body.model !== undefined) {
    if (!findModel(body.model)) return invalid(c, "That model is not available.");
    changes.model = body.model;
  }
  if (body.thinking_level !== undefined) {
    if (!thinkingLevels.has(body.thinking_level)) return invalid(c, "Unknown thinking level.");
    changes.thinkingLevel = body.thinking_level;
  }
  const [updated] = await db
    .update(thread)
    .set({ ...changes, version: row.version + 1 })
    .where(and(eq(thread.id, row.id), eq(thread.version, body.expected_version ?? row.version)))
    .returning();
  if (!updated) return fail(c, 409, "version_conflict", "The thread changed elsewhere.", { thread: view(row) });
  return c.json(view(updated));
});

threads.delete("/:id", async (c) => {
  const row = await owned(c);
  if (!row) return notFound(c);
  // Messages, images and runs go with it. The ledger keeps its rows.
  await db.delete(thread).where(eq(thread.id, row.id));
  return c.body(null, 204);
});

/** The text of a message worth searching: not the app's context block. */
export function searchText(content) {
  return content
    .filter((block) => block.type === "text" && !block.text?.startsWith("<scadifier_context>"))
    .map((block) => block.text)
    .join("\n")
    .slice(0, 20_000);
}

function problemWith(item) {
  if (!item || typeof item.client_msg_id !== "string" || !item.client_msg_id) return "Missing `client_msg_id`.";
  if (!["user", "assistant"].includes(item.role)) return "Unknown role.";
  if (!["message", "summary", "system_note"].includes(item.kind || "message")) return "Unknown kind.";
  if (!Array.isArray(item.content) || !item.content.every((b) => typeof b?.type === "string")) {
    return "`content` must be an array of content blocks.";
  }
  if (Buffer.byteLength(JSON.stringify(item.content)) > limits.messageBytes) return "A message is too large.";
  return null;
}

threads.post("/:id/messages", async (c) => {
  const body = await json(c);
  const batch = body.messages;
  if (!Array.isArray(batch) || !batch.length || batch.length > 100) return invalid(c, "Send 1 to 100 messages.");
  const problem = batch.map(problemWith).find(Boolean);
  if (problem) return invalid(c, problem);

  let title = null;
  const response = await db.transaction(async (tx) => {
    const row = await owned(c, c.req.param("id"), tx, true);
    if (!row) return notFound(c);
    if (leaseIsLive(row) && row.runId !== body.run_id) {
      return fail(c, 409, "run_active", "Another run is writing to this thread.", { run_device_id: row.runDeviceId });
    }
    const stored = await tx
      .select({ clientMsgId: message.clientMsgId, seq: message.seq })
      .from(message)
      .where(eq(message.threadId, row.id));
    const seqs = new Map(stored.map((m) => [m.clientMsgId, m.seq]));
    const fresh = batch.filter((m) => !seqs.has(m.client_msg_id));
    const replayed = batch.filter((m) => seqs.get(m.client_msg_id) > body.expected_last_seq).length;

    if (fresh.length) {
      if (body.expected_last_seq + replayed !== row.lastSeq) {
        const missing = await tx
          .select()
          .from(message)
          .where(and(eq(message.threadId, row.id), gt(message.seq, body.expected_last_seq || 0)))
          .orderBy(asc(message.seq));
        return fail(c, 409, "stale_sequence", "The thread has newer messages.", {
          last_seq: row.lastSeq,
          messages: missing.map(messageView),
        });
      }
      if (row.lastSeq + fresh.length > limits.messages) {
        return fail(c, 409, "message_limit", "This conversation is full. Start a new one.");
      }
      const referenced = new Set();
      eachBlock(fresh, (block) => isReference(block) && referenced.add(block.source.image_id));
      if (referenced.size) {
        const rows = await tx.select({ id: image.id }).from(image).where(eq(image.threadId, row.id));
        const known = new Set(rows.map((r) => r.id));
        if ([...referenced].some((id) => !known.has(id))) return invalid(c, "An image is not in this thread.");
      }

      let seq = row.lastSeq;
      const values = fresh.map((item) => {
        seqs.set(item.client_msg_id, ++seq);
        return {
          threadId: row.id,
          seq,
          clientMsgId: item.client_msg_id,
          role: item.role,
          kind: item.kind || "message",
          content: item.content,
          incomplete: item.incomplete === true,
          searchText: searchText(item.content),
          model: item.model ?? null,
          usage: item.usage ?? null,
          runId: item.run_id ?? body.run_id ?? null,
        };
      });
      await tx.insert(message).values(values);
      const answer = values.findLast((v) => v.role === "assistant" && v.searchText);
      await tx
        .update(thread)
        .set({ lastSeq: seq, updatedAt: new Date(), ...(answer && { snippet: answer.searchText.slice(0, 140) }) })
        .where(eq(thread.id, row.id));

      if (!row.title && answer) {
        const [first] = await tx
          .select({ searchText: message.searchText })
          .from(message)
          .where(and(eq(message.threadId, row.id), eq(message.role, "user")))
          .orderBy(asc(message.seq))
          .limit(1);
        if (first?.searchText) title = { userId: row.userId, threadId: row.id, request: first.searchText };
      }
    }
    return c.json({
      messages: batch.map((m) => ({ client_msg_id: m.client_msg_id, seq: seqs.get(m.client_msg_id) })),
      last_seq: Math.max(row.lastSeq, ...batch.map((m) => seqs.get(m.client_msg_id))),
    });
  });
  if (title) {
    generateTitle(title.userId, title.threadId, title.request).catch((error) =>
      log("title_failed", { error: error.name }, "ERROR"),
    );
  }
  return response;
});

threads.post("/:id/images", async (c) => {
  const row = await owned(c);
  if (!row) return notFound(c);
  const mime = c.req.header("content-type");
  if (!["image/png", "image/jpeg", "application/pdf"].includes(mime)) return invalid(c, "Send a PNG, JPEG or PDF.");
  const data = Buffer.from(await c.req.arrayBuffer());
  if (!data.length || data.length > limits.imageBytes) return invalid(c, "That file is empty or too large.");
  if (mime === "application/pdf" && data.subarray(0, 5).toString() !== "%PDF-") return invalid(c, "That is not a PDF.");
  const id = `img_${createHash("sha256").update(data).digest("hex")}`;

  const [{ used }] = await db
    .select({ used: sql`coalesce(sum(${image.size}), 0)` })
    .from(image)
    .where(eq(image.userId, row.userId));
  if (Number(used) + data.length > config.imageQuotaBytes) {
    return fail(c, 413, "storage_quota", "Image storage is full. Delete some conversations.");
  }
  const source = ["user_attachment", "render", "viewport"].includes(c.req.query("source"))
    ? c.req.query("source")
    : "render";
  await db
    .insert(image)
    .values({ id, threadId: row.id, userId: row.userId, mime, size: data.length, source, data })
    .onConflictDoNothing();
  return c.json({ image_id: id });
});

threads.get("/:id/images/:imageId", async (c) => {
  const [found] = await db
    .select({ mime: image.mime, data: image.data })
    .from(image)
    .where(
      and(
        eq(image.threadId, c.req.param("id")),
        eq(image.id, c.req.param("imageId")),
        eq(image.userId, c.get("userId")),
      ),
    );
  if (!found) return notFound(c);
  return c.body(found.data, 200, { "content-type": found.mime, "cache-control": "private" });
});

const leaseEnd = () => new Date(Date.now() + leaseSeconds * 1000);

threads.post("/:id/runs", async (c) => {
  const body = await json(c);
  if (typeof body.device_id !== "string" || !body.device_id) return invalid(c, "Missing `device_id`.");
  return db.transaction(async (tx) => {
    const row = await owned(c, c.req.param("id"), tx, true);
    if (!row) return notFound(c);
    // The same device may take over from itself, after a crash.
    if (leaseIsLive(row) && row.runDeviceId !== body.device_id) {
      return fail(c, 409, "run_active", "This conversation is running elsewhere.", {
        run_state: row.runState,
        run_device_id: row.runDeviceId,
        run_device_name: row.runDeviceName,
      });
    }
    if (row.runState === "running" && row.runId) {
      await tx.update(run).set({ outcome: "interrupted", endedAt: new Date() }).where(eq(run.id, row.runId));
    }
    const id = randomUUID();
    const expires = leaseEnd();
    await tx.insert(run).values({
      id,
      threadId: row.id,
      userId: row.userId,
      deviceId: body.device_id,
      model: findModel(body.model) ? body.model : row.model,
    });
    await tx
      .update(thread)
      .set({
        runState: "running",
        runId: id,
        runDeviceId: body.device_id,
        runDeviceName: String(body.device_name || "another Mac").slice(0, 100),
        runLeaseExpiresAt: expires,
        pendingToolUseId: null,
        // What was chosen for this run is what the thread uses from now on.
        ...(findModel(body.model) && { model: body.model }),
        ...(thinkingLevels.has(body.thinking_level) && { thinkingLevel: body.thinking_level }),
      })
      .where(eq(thread.id, row.id));
    return c.json({ run_id: id, lease_expires_at: expires }, 201);
  });
});

export const runs = new Hono();

async function ownedRun(c) {
  const [row] = await db
    .select()
    .from(run)
    .where(and(eq(run.id, c.req.param("id")), eq(run.userId, c.get("userId"))));
  return row;
}

runs.post("/:id/heartbeat", async (c) => {
  const row = await ownedRun(c);
  if (!row) return notFound(c);
  const expires = leaseEnd();
  const [updated] = await db
    .update(thread)
    .set({ runLeaseExpiresAt: expires })
    .where(and(eq(thread.id, row.threadId), eq(thread.runId, row.id), eq(thread.runState, "running")))
    .returning({ id: thread.id });
  if (!updated) return fail(c, 409, "lease_lost", "This run no longer holds the conversation.");
  return c.json({ lease_expires_at: expires });
});

runs.post("/:id/end", async (c) => {
  const body = await json(c);
  const row = await ownedRun(c);
  if (!row) return notFound(c);
  if (!outcomes.has(body.outcome)) return invalid(c, "Unknown outcome.");
  await db
    .update(run)
    .set({ outcome: body.outcome, stats: body.stats ?? null, endedAt: new Date() })
    .where(eq(run.id, row.id));
  const waiting = body.outcome === "awaiting_user";
  const model = { "gen_ai.request.model": row.model };
  metric("scadifier.agent.runs", 1, { outcome: body.outcome, ...model });
  histogram("scadifier.agent.run.duration", (Date.now() - row.startedAt) / 1000, { outcome: body.outcome, ...model }, "s");
  if (Number.isSafeInteger(body.stats?.cost_micro_usd)) {
    // Telemetry counts what runs cost us, not what the app showed for them.
    histogram("scadifier.agent.run.cost", toProviderMicroUSD(body.stats.cost_micro_usd) / 1_000_000, model, "USD");
  }
  await db
    .update(thread)
    .set({
      runState: waiting ? "awaiting_user" : "idle",
      pendingToolUseId: waiting ? (body.pending_tool_use_id ?? null) : null,
      lastOutcome: body.outcome,
      runLeaseExpiresAt: null,
      updatedAt: new Date(),
    })
    .where(and(eq(thread.id, row.threadId), eq(thread.runId, row.id)));
  return c.json({ ok: true });
});
