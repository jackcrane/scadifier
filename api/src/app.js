import { readFileSync } from "node:fs";
import { Hono } from "hono";
import { agent } from "./agent/index.js";
import { auth } from "./auth.js";

const page = readFileSync(new URL("./index.html", import.meta.url), "utf8");

export const app = new Hono();

app.get("/", (c) => c.html(page));
app.get("/health", (c) => c.json({ ok: true }));
app.on(["GET", "POST"], "/api/auth/*", (c) => auth.handler(c.req.raw));
app.route("/v1/agent", agent);
