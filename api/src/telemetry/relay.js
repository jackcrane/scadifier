// POST /v1/telemetry/otlp/v1/traces: the app's spans, passed on to the collector.
// Only known attributes get through, never content, and who sent them is decided
// here. Tool metrics are counted from the same spans.
import { Hono } from "hono";
import { bodyLimit } from "hono/body-limit";
import { fail, hashUser, requireUser } from "../agent/auth.js";
import { findModel } from "../agent/config.js";
import { tools } from "./names.js";
import { attributes, count, post, record, resource, value } from "./otel.js";

const allowed = new Set([
  "gen_ai.agent.name",
  "gen_ai.conversation.id",
  "gen_ai.request.model",
  "gen_ai.tool.name",
  "gen_ai.tool.call.id",
  "gen_ai.usage.input_tokens",
  "gen_ai.usage.output_tokens",
  "scadifier.run.id",
  "scadifier.run.outcome",
  "scadifier.run.turns",
  "scadifier.run.tool_calls",
  "scadifier.cost.usd",
  "scadifier.turn.index",
  "scadifier.ttft_ms",
  "scadifier.retries",
  "scadifier.stop_reason",
  "scadifier.tool.outcome",
  "scadifier.tool.error_class",
  "scadifier.tool.input_bytes",
  "scadifier.tool.output_bytes",
  "scadifier.human_wait",
  "scadifier.gate.accepted",
  "scadifier.compile.issue_kinds",
  "scadifier.render.views",
  "scadifier.render.tile_px",
]);
const resourceKeys = new Set(["service.version", "os.version", "scadifier.device.id"]);
const spanNames = /^(invoke_agent [\w-]+|chat [\w.-]+|execute_tool \w+|openscad\.(compile|eval_check)|render\.offscreen)$/;
const issueKinds = new Set(
  "unknown_module unknown_function unknown_variable empty_geometry non_manifold assert_failed syntax other".split(" "),
);
const hex = (text, length) => typeof text === "string" && new RegExp(`^[0-9a-f]{${length}}$`).test(text);

const plain = (v) => v?.stringValue ?? v?.boolValue ?? (v?.intValue !== undefined ? Number(v.intValue) : v?.doubleValue);

/** The attributes allowed through, as a plain object. */
function keep(list, keys) {
  const result = {};
  for (const { key, value: v } of Array.isArray(list) ? list.slice(0, 64) : []) {
    const found = plain(v);
    // A long string would be content.
    if (keys.has(key) && found !== undefined && !(typeof found === "string" && found.length > 200)) result[key] = found;
  }
  return result;
}

export function clean(span, userId) {
  if (!hex(span?.traceId, 32) || !hex(span.spanId, 16) || !spanNames.test(span.name || "")) return null;
  const kept = keep(span.attributes, allowed);
  const time = (text) => (/^\d{1,20}$/.test(text) ? String(text) : "0");
  return {
    traceId: span.traceId,
    spanId: span.spanId,
    parentSpanId: hex(span.parentSpanId, 16) ? span.parentSpanId : undefined,
    name: span.name,
    kind: [1, 3].includes(span.kind) ? span.kind : 1,
    startTimeUnixNano: time(span.startTimeUnixNano),
    endTimeUnixNano: time(span.endTimeUnixNano),
    attributes: attributes({ ...kept, "scadifier.user.id": hashUser(userId) }),
    status: span.status?.code === 2 ? { code: 2 } : undefined,
    links: (span.links || [])
      .slice(0, 4)
      .filter((link) => hex(link.traceId, 32) && hex(link.spanId, 16))
      .map(({ traceId, spanId }) => ({ traceId, spanId })),
  };
}

function measure(span) {
  const found = Object.fromEntries(span.attributes.map((a) => [a.key, plain(a.value)]));
  const seconds = Number(BigInt(span.endTimeUnixNano) - BigInt(span.startTimeUnixNano)) / 1e9;
  const tool = found["gen_ai.tool.name"];
  // Only known names, so the metrics stay few.
  const name = found["gen_ai.request.model"];
  const model = { "gen_ai.request.model": findModel(name) ? name : "unknown" };
  if (span.name.startsWith("execute_tool ") && tools.has(tool)) {
    const outcome = ["ok", "error", "cancelled"].includes(found["scadifier.tool.outcome"])
      ? found["scadifier.tool.outcome"]
      : "ok";
    count("scadifier.tool.calls", 1, { tool, outcome, ...model });
    if (!found["scadifier.human_wait"]) record("scadifier.tool.duration", seconds, { tool, ...model }, "s");
    if (outcome === "error") count("scadifier.tool.errors", 1, { tool, error_class: "tool", ...model });
    if (found["scadifier.gate.accepted"] !== undefined) {
      const decision = found["scadifier.gate.accepted"] ? "accepted" : "rejected";
      count("scadifier.gate.decisions", 1, { decision, ...model });
    }
  }
  if (span.name.startsWith("openscad.")) {
    const phase = span.name.slice("openscad.".length);
    record("scadifier.compile.duration", seconds, { backend: "manifold", phase, ...model }, "s");
    for (const kind of String(found["scadifier.compile.issue_kinds"] || "").split(",")) {
      if (issueKinds.has(kind)) count("scadifier.compile.issues", 1, { kind, phase, ...model });
    }
  }
  if (span.name === "render.offscreen") record("scadifier.render.duration", seconds, model, "s");
}

const recent = new Map();

function limited(userId, now = Date.now()) {
  const times = (recent.get(userId) || []).filter((at) => now - at < 60_000);
  const over = times.length >= 120;
  if (!over) times.push(now);
  recent.set(userId, times);
  return over;
}

export const telemetry = new Hono();
telemetry.use("*", requireUser);
telemetry.use(
  "*",
  bodyLimit({
    maxSize: 256 * 1024,
    onError: (c) => {
      count("scadifier.telemetry.relay.dropped", 1, { reason: "too_large" });
      return fail(c, 413, "request_too_large", "Too much at once.");
    },
  }),
);

telemetry.post("/otlp/v1/traces", async (c) => {
  const userId = c.get("userId");
  if (limited(userId)) {
    count("scadifier.telemetry.relay.dropped", 1, { reason: "rate_limited" });
    return fail(c, 429, "rate_limited", "Too many requests.");
  }
  const body = await c.req.json().catch(() => null);
  if (!Array.isArray(body?.resourceSpans)) return fail(c, 400, "invalid_request_error", "Send OTLP JSON.");
  const sent = body.resourceSpans.flatMap((r) => (r.scopeSpans || []).flatMap((s) => s.spans || []));
  const spans = sent.slice(0, 512).map((span) => clean(span, userId)).filter(Boolean);
  if (spans.length < sent.length) count("scadifier.telemetry.relay.dropped", sent.length - spans.length, { reason: "invalid" });
  spans.forEach(measure);

  const given = keep(body.resourceSpans[0]?.resource?.attributes, resourceKeys);
  const attributesOfApp = [
    ...resource().attributes.filter((a) => a.key !== "service.name"),
    { key: "service.name", value: value("scadifier-app") },
    ...attributes(given),
  ];
  if (spans.length) {
    await post("traces", {
      resourceSpans: [{ resource: { attributes: attributesOfApp }, scopeSpans: [{ scope: { name: "scadifier" }, spans }] }],
    });
  }
  return c.json({});
});
