import { fileURLToPath } from "node:url";
import { serveStatic } from "@hono/node-server/serve-static";
import { Hono } from "hono";
import { agent } from "./agent/index.js";
import { auth } from "./auth.js";
import { billing } from "./billing/index.js";
import { webhook } from "./billing/webhooks.js";
import { traceRequests } from "./telemetry/http.js";
import { telemetry } from "./telemetry/relay.js";

// The web app in app/, as `npm run build` leaves it. The Dockerfile puts it at
// the same place relative to this file.
const web = fileURLToPath(new URL("../../app/dist", import.meta.url));
// The paths app/src/App.jsx draws.
const pages = ["/", "/login", "/register", "/welcome", "/account", "/terms", "/privacy"];

export const app = new Hono();

app.use("*", traceRequests);
app.get("/health", (c) => c.json({ ok: true }));
app.on(["GET", "POST"], "/api/auth/*", (c) => auth.handler(c.req.raw));
app.post("/api/stripe/webhook", webhook);
app.route("/v1/billing", billing);
app.route("/v1/agent", agent);
app.route("/v1/telemetry", telemetry);
app.on("GET", pages, serveStatic({ path: `${web}/index.html` }));
app.get("*", serveStatic({ root: web }));
