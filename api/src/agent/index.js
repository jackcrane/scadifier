import { Hono } from "hono";
import { bodyLimit } from "hono/body-limit";
import { fail, requireUser } from "./auth.js";
import { config, models } from "./config.js";
import { toUserMicroUSD } from "../billing/money.js";
import { freshAllowance } from "../billing/reconcile.js";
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
// A share of the cycle's allowance, so that what the calls cost stays on the server.
agent.get("/usage", async (c) => {
  const { subscribed, limit, used, topUpRemaining } = await freshAllowance(c.get("userId"));
  return c.json({
    subscribed,
    period_percent: limit ? Math.min(100, (used / limit) * 100) : 0,
    topup_balance_micro_usd: toUserMicroUSD(topUpRemaining),
  });
});
agent.post("/messages", postMessages);
agent.route("/threads", threads);
agent.route("/runs", runs);
