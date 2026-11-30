import { serve } from "@hono/node-server";
import { app } from "./app.js";
import { startSweeping } from "./billing/reconcile.js";
import { env } from "./env.js";
import { enabled, flush, log } from "./telemetry/otel.js";

const server = serve({ fetch: app.fetch, port: env.port }, ({ port }) => {
  log("listening", { port, telemetry: enabled() ? process.env.OTEL_EXPORTER_OTLP_ENDPOINT : "off" });
});

startSweeping();

// Cloud hosts send SIGTERM on redeploy.
for (const signal of ["SIGINT", "SIGTERM"]) {
  process.once(signal, () => server.close(() => flush(true).finally(() => process.exit(0))));
}
