// A small OTLP/HTTP exporter for traces, logs and metrics, in the JSON encoding.
// Configured by the standard OTEL_* variables; off unless an endpoint is set.
// A collector that is slow or missing never slows or breaks a request: what
// cannot be sent is dropped.
import { AsyncLocalStorage } from "node:async_hooks";
import { randomBytes } from "node:crypto";

const maxQueued = 2048;
const context = new AsyncLocalStorage();
const queues = { traces: [], logs: [] };
const sums = new Map();
const histograms = new Map();
const started = now();
let timer;
let metricsDue = 0;

export const enabled = () => Boolean(process.env.OTEL_EXPORTER_OTLP_ENDPOINT) && process.env.OTEL_SDK_DISABLED !== "true";

function now() {
  return BigInt(Math.round((performance.timeOrigin + performance.now()) * 1000)) * 1000n;
}

export function value(input) {
  if (typeof input === "boolean") return { boolValue: input };
  if (typeof input === "number") {
    return Number.isSafeInteger(input) ? { intValue: String(input) } : { doubleValue: input };
  }
  if (Array.isArray(input)) return { arrayValue: { values: input.map(value) } };
  if (input && typeof input === "object") return { kvlistValue: { values: attributes(input) } };
  return { stringValue: String(input) };
}

export const attributes = (object = {}) =>
  Object.entries(object)
    .filter(([, v]) => v !== undefined && v !== null)
    .map(([key, v]) => ({ key, value: value(v) }));

export function resource() {
  const extra = Object.fromEntries(
    (process.env.OTEL_RESOURCE_ATTRIBUTES || "")
      .split(",")
      .filter((pair) => pair.includes("="))
      .map((pair) => pair.split("=").map((part) => decodeURIComponent(part.trim()))),
  );
  return { attributes: attributes({ ...extra, "service.name": process.env.OTEL_SERVICE_NAME || "scadifier-api" }) };
}

const scope = { name: "scadifier", version: "1" };

/** `{ traceId, spanId }` from a W3C `traceparent`, or `undefined`. */
export function parseTraceparent(header) {
  const match = /^00-([0-9a-f]{32})-([0-9a-f]{16})-[0-9a-f]{2}$/.exec(header || "");
  return match && !/^0+$/.test(match[1]) ? { traceId: match[1], spanId: match[2] } : undefined;
}

export const currentSpan = () => context.getStore();
export const withSpan = (span, work) => context.run(span, work);

const kinds = { internal: 1, server: 2, client: 3 };

export function startSpan(name, { kind = "internal", parent = currentSpan(), attributes: initial = {} } = {}) {
  const span = {
    traceId: parent?.traceId || randomBytes(16).toString("hex"),
    spanId: randomBytes(8).toString("hex"),
    name,
    attributes: { ...initial },
    status: undefined,
    ended: false,
    set(more) {
      Object.assign(span.attributes, more);
    },
    fail(type) {
      span.status = { code: 2, message: type };
      span.attributes["error.type"] = type;
    },
    end() {
      if (span.ended) return;
      span.ended = true;
      enqueue("traces", {
        traceId: span.traceId,
        spanId: span.spanId,
        parentSpanId: parent?.spanId,
        name: span.name,
        kind: kinds[kind],
        startTimeUnixNano: String(start),
        endTimeUnixNano: String(now()),
        attributes: attributes(span.attributes),
        status: span.status,
      });
    },
  };
  const start = now();
  return span;
}

/** A log record, tied to the span it was written in. */
export function emitLog(body, more = {}, { severity = "INFO", span = currentSpan() } = {}) {
  enqueue("logs", {
    timeUnixNano: String(now()),
    severityNumber: { INFO: 9, WARN: 13, ERROR: 17 }[severity],
    severityText: severity,
    body: value(body),
    attributes: attributes(more),
    traceId: span?.traceId,
    spanId: span?.spanId,
  });
}

/** Structured application log: to the console and, with the same fields, to the collector. */
export function log(event, fields = {}, severity = "INFO") {
  const span = currentSpan();
  const line = JSON.stringify({ level: severity.toLowerCase(), event, ...fields, trace_id: span?.traceId });
  (severity === "ERROR" ? console.error : console.log)(line);
  emitLog(event, { "event.name": event, ...fields }, { severity });
}

const point = (name, unit, labels) => [JSON.stringify([name, labels]), { name, unit, labels }];

export function count(name, amount, labels = {}, unit = "1") {
  if (!enabled()) return;
  const [key, base] = point(name, unit, labels);
  const entry = sums.get(key) || { ...base, total: 0 };
  entry.total += amount;
  sums.set(key, entry);
  schedule();
}

const bounds = {
  s: [0.1, 0.25, 0.5, 1, 2.5, 5, 10, 20, 40, 80, 160],
  "{token}": [100, 500, 1000, 5000, 10000, 25000, 50000, 100000, 250000, 1000000],
  1: [1, 2, 3, 5, 8, 13, 21, 34, 55],
  USD: [0.001, 0.005, 0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1, 2, 5],
};

export function record(name, amount, labels = {}, unit = "1") {
  if (!enabled()) return;
  const [key, base] = point(name, unit, labels);
  const edges = bounds[unit] || bounds[1];
  const entry = histograms.get(key) || {
    ...base,
    edges,
    buckets: new Array(edges.length + 1).fill(0),
    count: 0,
    sum: 0,
    min: amount,
    max: amount,
  };
  const index = edges.findIndex((edge) => amount <= edge);
  entry.buckets[index < 0 ? edges.length : index]++;
  entry.count++;
  entry.sum += amount;
  entry.min = Math.min(entry.min, amount);
  entry.max = Math.max(entry.max, amount);
  histograms.set(key, entry);
  schedule();
}

function metrics() {
  const time = String(now());
  const base = (entry) => ({
    attributes: attributes(entry.labels),
    startTimeUnixNano: String(started),
    timeUnixNano: time,
  });
  const byName = new Map();
  const metric = (entry, kind) => {
    if (!byName.has(entry.name)) {
      const data = { dataPoints: [], aggregationTemporality: 2, ...(kind === "sum" && { isMonotonic: true }) };
      byName.set(entry.name, { name: entry.name, unit: entry.unit, [kind]: data });
    }
    return byName.get(entry.name)[kind].dataPoints;
  };
  for (const entry of sums.values()) {
    // Money comes in fractions; everything else counted is whole.
    const total = entry.unit === "USD" ? { asDouble: entry.total } : { asInt: String(Math.round(entry.total)) };
    metric(entry, "sum").push({ ...base(entry), ...total });
  }
  for (const entry of histograms.values()) {
    metric(entry, "histogram").push({
      ...base(entry),
      count: String(entry.count),
      sum: entry.sum,
      min: entry.min,
      max: entry.max,
      bucketCounts: entry.buckets.map(String),
      explicitBounds: entry.edges,
    });
  }
  return [...byName.values()];
}

function enqueue(signal, item) {
  if (!enabled()) return;
  if (queues[signal].length >= maxQueued) queues[signal].shift();
  queues[signal].push(item);
  schedule();
}

function schedule() {
  timer ??= setTimeout(() => {
    timer = undefined;
    flush();
  }, 1000).unref();
}

export async function post(signal, body) {
  if (!enabled()) return;
  const endpoint = process.env.OTEL_EXPORTER_OTLP_ENDPOINT.replace(/\/$/, "");
  try {
    await fetch(`${endpoint}/v1/${signal}`, {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify(body),
      signal: AbortSignal.timeout(3000),
    });
  } catch {
    // Dropped.
  }
}

/** Sends what is waiting. Metrics go no more often than their interval unless `all`. */
export async function flush(all = false) {
  const work = [];
  const spans = queues.traces.splice(0);
  if (spans.length) {
    work.push(post("traces", { resourceSpans: [{ resource: resource(), scopeSpans: [{ scope, spans }] }] }));
  }
  const records = queues.logs.splice(0);
  if (records.length) {
    work.push(post("logs", { resourceLogs: [{ resource: resource(), scopeLogs: [{ scope, logRecords: records }] }] }));
  }
  const interval = Number(process.env.OTEL_METRIC_EXPORT_INTERVAL || 10_000);
  if ((sums.size || histograms.size) && (all || Date.now() >= metricsDue)) {
    metricsDue = Date.now() + interval;
    const data = { resourceMetrics: [{ resource: resource(), scopeMetrics: [{ scope, metrics: metrics() }] }] };
    work.push(post("metrics", data));
  }
  await Promise.all(work);
}
