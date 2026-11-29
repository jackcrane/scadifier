import { serve } from "@hono/node-server";
import { app } from "./app.js";
import { env } from "./env.js";

const server = serve({ fetch: app.fetch, port: env.port }, ({ port }) => {
  console.log(`Listening on port ${port}`);
});

// Cloud hosts send SIGTERM on redeploy.
for (const signal of ["SIGINT", "SIGTERM"]) {
  process.once(signal, () => server.close(() => process.exit(0)));
}
