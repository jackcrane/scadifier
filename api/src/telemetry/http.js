// A server span for each API request, continuing the app's trace if it sent one.
import { parseTraceparent, startSpan, withSpan } from "./otel.js";

// Too frequent, or about telemetry itself.
const quiet = /^\/(health$|v1\/telemetry\/)|\/heartbeat$/;

export async function traceRequests(c, next) {
  if (quiet.test(c.req.path)) return next();
  const span = startSpan(c.req.method, {
    kind: "server",
    parent: parseTraceparent(c.req.header("traceparent")),
    attributes: { "http.request.method": c.req.method, "url.path": c.req.path },
  });
  c.set("span", span);
  try {
    await withSpan(span, next);
    span.set({ "http.response.status_code": c.res.status });
    if (c.res.status >= 500) span.fail(String(c.res.status));
    c.res.headers.set("X-Trace-Id", span.traceId);
  } catch (error) {
    span.fail(error.name);
    throw error;
  } finally {
    // The path without the ids, to group by.
    const route = c.req.path.replace(/\/(img_[0-9a-f]+|[0-9a-f-]{36})(?=\/|$)/g, "/:id");
    span.name = `${c.req.method} ${route}`;
    span.set({ "http.route": route });
    span.end();
  }
}
