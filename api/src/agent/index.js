import { Hono } from "hono";
import { bodyLimit } from "hono/body-limit";
import { fail, requireUser } from "./auth.js";
import { config, models } from "./config.js";
import { spentThisMonth } from "./ledger.js";
import { postMessages } from "./messages.js";
import { runs, threads } from "./threads.js";

export const agent = new Hono();

agent.use("*", requireUser);
agent.use(
  "*",
  bodyLimit({
    maxSize: 20 * 1024 * 1024,
    onError: (c) => fail(c, 413, "request_too_large", "The request is too large."),
  }),
);
agent.get("/models", (c) => c.json({ default: config.defaultModel, models: models.filter((m) => m.vision) }));
agent.get("/usage", async (c) => c.json({ month_cost_micro_usd: await spentThisMonth(c.get("userId")) }));
agent.post("/messages", postMessages);
agent.route("/threads", threads);
agent.route("/runs", runs);
