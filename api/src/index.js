import { readFileSync } from "node:fs";
import { serve } from "@hono/node-server";
import { Hono } from "hono";
import { auth } from "./auth.js";
import { env } from "./env.js";

const page = readFileSync(new URL("./index.html", import.meta.url), "utf8");
const app = new Hono();

app.get("/", (c) => c.html(page));
app.get("/health", (c) => c.json({ ok: true }));
app.on(["GET", "POST"], "/api/auth/*", (c) => auth.handler(c.req.raw));

const server = serve({ fetch: app.fetch, port: env.port }, ({ port }) => {
  console.log(`Listening on port ${port}`);
});

// Cloud hosts send SIGTERM on redeploy.
for (const signal of ["SIGINT", "SIGTERM"]) {
  process.once(signal, () => server.close(() => process.exit(0)));
}
