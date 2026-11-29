// POST /v1/agent/messages: checks the request, forwards it to Anthropic and
// streams the answer back, counting what it cost. Logs never hold content.
import { findModel, config } from "./config.js";
import { fail, hashUser } from "./auth.js";
import { resolveImages } from "./images.js";
import { overQuota, record } from "./ledger.js";
import { usageReader } from "./stream.js";

const allowedFields = new Set([
  "model",
  "max_tokens",
  "messages",
  "system",
  "tools",
  "tool_choice",
  "thinking",
  "output_config",
  "cache_control",
  "stream",
]);
const toolFields = new Set(["name", "description", "input_schema", "cache_control", "eager_input_streaming"]);

/** What is wrong with a request body, or `null`. */
export function validate(body) {
  if (!body || typeof body !== "object" || Array.isArray(body)) return "The body must be a JSON object.";
  const unknown = Object.keys(body).filter((key) => !allowedFields.has(key));
  if (unknown.length) return `Unknown fields: ${unknown.join(", ")}.`;
  if (!findModel(body.model)) return "That model is not available.";
  if (!Array.isArray(body.messages) || !body.messages.length) return "`messages` must be a non-empty array.";
  if (!Number.isInteger(body.max_tokens) || body.max_tokens < 1) return "`max_tokens` must be a positive integer.";
  if (body.stream !== true) return "`stream` must be true.";
  if (body.tools !== undefined) {
    if (!Array.isArray(body.tools)) return "`tools` must be an array.";
    // Only the app's own tools: a server tool has a `type` and none of these.
    const isClientTool = (tool) =>
      tool && typeof tool.name === "string" && tool.input_schema && Object.keys(tool).every((k) => toolFields.has(k));
    if (!body.tools.every(isClientTool)) return "Only client-defined tools are allowed.";
  }
  // The app never sends files or links for the server to fetch.
  const json = JSON.stringify(body.messages);
  if (/"source":\{[^{}]*"type":"(url|file)"/.test(json)) return "Images must be uploaded to the thread.";
  return null;
}

const recent = new Map();

/** Seconds to wait, or 0. One window per user, per process. */
export function rateLimit(userId, now = Date.now()) {
  const times = (recent.get(userId) || []).filter((at) => now - at < 60_000);
  if (times.length >= config.requestsPerMinute) return Math.ceil((60_000 - (now - times[0])) / 1000);
  times.push(now);
  recent.set(userId, times);
  return 0;
}

export async function postMessages(c) {
  const userId = c.get("userId");
  if (config.disabled || !config.anthropicKey) {
    return fail(c, 503, "agent_disabled", "The assistant is turned off for now. Try again later.");
  }
  const body = await c.req.json().catch(() => null);
  const problem = validate(body);
  if (problem) return fail(c, 400, "invalid_request_error", problem);

  const wait = rateLimit(userId);
  if (wait) {
    return fail(c, 429, "rate_limited", "Too many requests.", {}, { "retry-after": String(wait) });
  }
  if (await overQuota(userId)) {
    return fail(c, 429, "quota_exceeded", "You've reached your usage limit.", {}, { "retry-after": "3600" });
  }

  const threadId = c.req.header("X-Agent-Thread-Id") || null;
  const runId = c.req.header("X-Agent-Run-Id") || null;
  const missing = await resolveImages(body.messages, userId, threadId);
  if (missing.length) return fail(c, 400, "unknown_image", "An image is not in this thread.", { image_ids: missing });

  body.max_tokens = Math.min(body.max_tokens, config.maxOutputTokens);
  body.metadata = { user_id: hashUser(userId) };

  const started = Date.now();
  const abort = new AbortController();
  const call = { userId, threadId, runId, operation: "agent_turn", model: body.model };
  let upstream;
  try {
    upstream = await fetch(`${config.anthropicURL}/v1/messages`, {
      method: "POST",
      headers: {
        "content-type": "application/json",
        "x-api-key": config.anthropicKey,
        "anthropic-version": config.anthropicVersion,
      },
      body: JSON.stringify(body),
      signal: AbortSignal.any([abort.signal, c.req.raw.signal]),
    });
  } catch (error) {
    log({ ...call, status: 502, error: error.name });
    return fail(c, 502, "upstream_unreachable", "The AI provider could not be reached.");
  }
  const requestId = upstream.headers.get("request-id");

  if (!upstream.ok) {
    log({ ...call, status: upstream.status, requestId });
    await record({ ...call, status: upstream.status, upstreamRequestId: requestId, latencyMs: Date.now() - started });
    // Status and body as they came, so the app can tell what to retry.
    const headers = { "content-type": upstream.headers.get("content-type") || "application/json" };
    const retryAfter = upstream.headers.get("retry-after");
    if (retryAfter) headers["retry-after"] = retryAfter;
    return new Response(await upstream.text(), { status: upstream.status, headers });
  }

  const reader = upstream.body.getReader();
  const counter = usageReader();
  let settled;
  /** Once, however the stream ends. */
  const settle = () => {
    settled ??= (async () => {
      const { usage, complete, firstTokenAt } = counter.result;
      log({ ...call, status: upstream.status, requestId, complete, ms: Date.now() - started });
      return record({
        ...call,
        usage,
        status: upstream.status,
        upstreamRequestId: requestId,
        usagePartial: !complete,
        streamComplete: complete,
        latencyMs: Date.now() - started,
        ttftMs: firstTokenAt && firstTokenAt - started,
      });
    })();
    return settled;
  };
  const report = (controller, figures) => {
    const separator = counter.isMidEvent ? "\n\n" : "";
    const event = `${separator}event: scadifier_usage\ndata: ${JSON.stringify(figures)}\n\n`;
    controller.enqueue(new TextEncoder().encode(event));
  };

  const stream = new ReadableStream({
    async pull(controller) {
      try {
        const { done, value } = await reader.read();
        if (!done) {
          counter.push(value);
          controller.enqueue(value);
          return;
        }
      } catch {
        // Cut off partway: what arrived is still counted, and reported below.
      }
      try {
        report(controller, await settle());
      } catch (error) {
        console.error(JSON.stringify({ level: "error", event: "ledger_failed", message: error.message }));
      }
      try {
        controller.close();
      } catch {
        // Already cancelled by the app.
      }
    },
    async cancel() {
      abort.abort();
      await settle().catch(() => {});
    },
  });

  return new Response(stream, {
    headers: {
      "content-type": "text/event-stream",
      "cache-control": "no-cache",
      "x-accel-buffering": "no",
    },
  });
}

function log({ userId, ...fields }) {
  console.log(JSON.stringify({ level: "info", event: "agent_call", user: hashUser(userId), ...fields }));
}
