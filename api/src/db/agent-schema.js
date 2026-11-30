// The agent's tables. Unlike schema.js, this file is written by hand.
import {
  bigint,
  boolean,
  customType,
  index,
  integer,
  jsonb,
  pgTable,
  primaryKey,
  text,
  timestamp,
  unique,
} from "drizzle-orm/pg-core";
import { user } from "./schema.js";

const bytea = customType({ dataType: () => "bytea" });
const time = (name) => timestamp(name, { withTimezone: true });
const owner = () =>
  text("user_id")
    .notNull()
    .references(() => user.id, { onDelete: "cascade" });

export const thread = pgTable(
  "agent_thread",
  {
    id: text("id").primaryKey(),
    userId: owner(),
    title: text("title"),
    titleSource: text("title_source").notNull().default("auto"),
    model: text("model").notNull(),
    thinkingLevel: text("thinking_level").notNull().default("standard"),
    createdAt: time("created_at").notNull().defaultNow(),
    updatedAt: time("updated_at").notNull().defaultNow(),
    archivedAt: time("archived_at"),
    pinned: boolean("pinned").notNull().default(false),
    // Reserved for scoping threads to projects.
    projectRef: jsonb("project_ref"),
    version: integer("version").notNull().default(1),
    runState: text("run_state").notNull().default("idle"),
    runId: text("run_id"),
    runDeviceId: text("run_device_id"),
    runDeviceName: text("run_device_name"),
    runLeaseExpiresAt: time("run_lease_expires_at"),
    pendingToolUseId: text("pending_tool_use_id"),
    lastOutcome: text("last_outcome"),
    lastSeq: integer("last_seq").notNull().default(0),
    snippet: text("snippet"),
    inputTokens: bigint("input_tokens", { mode: "number" }).notNull().default(0),
    outputTokens: bigint("output_tokens", { mode: "number" }).notNull().default(0),
    cacheReadTokens: bigint("cache_read_tokens", { mode: "number" }).notNull().default(0),
    cacheWriteTokens: bigint("cache_write_tokens", { mode: "number" }).notNull().default(0),
    costMicroUSD: bigint("cost_micro_usd", { mode: "number" }).notNull().default(0),
  },
  (table) => [index("agent_thread_user_idx").on(table.userId, table.updatedAt)],
);

export const message = pgTable(
  "agent_message",
  {
    threadId: text("thread_id")
      .notNull()
      .references(() => thread.id, { onDelete: "cascade" }),
    seq: integer("seq").notNull(),
    clientMsgId: text("client_msg_id").notNull(),
    role: text("role").notNull(),
    kind: text("kind").notNull().default("message"),
    // Content blocks exactly as the Messages API has them.
    content: jsonb("content").notNull(),
    incomplete: boolean("incomplete").notNull().default(false),
    searchText: text("search_text").notNull().default(""),
    model: text("model"),
    usage: jsonb("usage"),
    runId: text("run_id"),
    createdAt: time("created_at").notNull().defaultNow(),
  },
  (table) => [
    primaryKey({ columns: [table.threadId, table.seq] }),
    unique("agent_message_client_id").on(table.threadId, table.clientMsgId),
  ],
);

export const image = pgTable(
  "agent_image",
  {
    // `img_` and the SHA-256 of the bytes, so uploading twice stores once.
    id: text("id").notNull(),
    threadId: text("thread_id")
      .notNull()
      .references(() => thread.id, { onDelete: "cascade" }),
    userId: owner(),
    mime: text("mime").notNull(),
    size: integer("size").notNull(),
    source: text("source").notNull(),
    data: bytea("data").notNull(),
    createdAt: time("created_at").notNull().defaultNow(),
  },
  (table) => [
    primaryKey({ columns: [table.threadId, table.id] }),
    index("agent_image_user_idx").on(table.userId),
  ],
);

export const run = pgTable(
  "agent_run",
  {
    id: text("id").primaryKey(),
    threadId: text("thread_id")
      .notNull()
      .references(() => thread.id, { onDelete: "cascade" }),
    userId: owner(),
    deviceId: text("device_id").notNull(),
    model: text("model").notNull(),
    startedAt: time("started_at").notNull().defaultNow(),
    endedAt: time("ended_at"),
    outcome: text("outcome"),
    stats: jsonb("stats"),
  },
  (table) => [index("agent_run_thread_idx").on(table.threadId)],
);

/** The ledger: one row per call to the model. It outlives deleted threads. */
export const usage = pgTable(
  "ai_usage",
  {
    id: text("id").primaryKey(),
    at: time("ts").notNull().defaultNow(),
    userId: owner(),
    threadId: text("thread_id"),
    runId: text("run_id"),
    operation: text("operation").notNull(),
    model: text("model").notNull(),
    upstreamRequestId: text("upstream_request_id"),
    inputTokens: integer("input_tokens").notNull().default(0),
    outputTokens: integer("output_tokens").notNull().default(0),
    cacheCreationTokens: integer("cache_creation_tokens").notNull().default(0),
    cacheReadTokens: integer("cache_read_tokens").notNull().default(0),
    costMicroUSD: bigint("cost_micro_usd", { mode: "number" }),
    /** How much of the cost came out of top-ups rather than the subscription. */
    topUpMicroUSD: bigint("topup_micro_usd", { mode: "number" }).notNull().default(0),
    priceTableVersion: text("price_table_version").notNull(),
    status: integer("status").notNull(),
    usagePartial: boolean("usage_partial").notNull().default(false),
    streamComplete: boolean("stream_complete").notNull().default(false),
    latencyMs: integer("latency_ms"),
    ttftMs: integer("ttft_ms"),
  },
  (table) => [index("ai_usage_user_idx").on(table.userId, table.at)],
);
