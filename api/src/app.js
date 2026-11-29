import { readFileSync } from "node:fs";
import { Hono } from "hono";
import { agent } from "./agent/index.js";
import { auth } from "./auth.js";
import { traceRequests } from "./telemetry/http.js";
import { telemetry } from "./telemetry/relay.js";

const page = readFileSync(new URL("./index.html", import.meta.url), "utf8");

export const app = new Hono();

app.use("*", traceRequests);
app.get("/", (c) => c.html(page));
app.get("/health", (c) => c.json({ ok: true }));
app.on(["GET", "POST"], "/api/auth/*", (c) => auth.handler(c.req.raw));
app.route("/v1/agent", agent);
app.route("/v1/telemetry", telemetry);
