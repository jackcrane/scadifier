// The account page's billing, for the logged in user.
import { Hono } from "hono";
import { auth } from "../auth.js";
import { env } from "../env.js";
import { log } from "../telemetry/otel.js";
import { allowanceOf } from "./allowance.js";
import { closeAccount } from "./close.js";
import { toUserMicroUSD } from "./money.js";
import { BillingError } from "./stripe.js";
import {
  confirmCheckout,
  createCheckout,
  createPortal,
  currentAccount,
  refreshAccount,
  savedCard,
} from "./subscriptions.js";
import { amounts, createTopUp, reconcileTopUps } from "./topups.js";

export const billing = new Hono();

billing.use("*", async (c, next) => {
  const session = await auth.api.getSession({ headers: c.req.raw.headers });
  if (!session) return c.json({ error: { type: "unauthorized", message: "Log in again." } }, 401);
  // These spend money, and are asked for with a cookie: only our own pages may.
  if (c.req.method !== "GET") {
    const json = c.req.header("content-type")?.startsWith("application/json");
    if (!json || !env.webOrigins.includes(c.req.header("origin"))) {
      return c.json({ error: { type: "forbidden", message: "Not allowed from here." } }, 403);
    }
  }
  c.set("user", session.user);
  await next();
});

billing.onError((error, c) => {
  if (error instanceof BillingError) {
    return c.json({ error: { type: error.type, message: error.message } }, error.status);
  }
  log("billing_failed", { path: c.req.path, error: error.message }, "ERROR");
  return c.json({ error: { type: "server_error", message: "Something went wrong with payments." } }, 500);
});

const body = (c) => c.req.json().catch(() => ({}));

/** Used if Stripe can't be reached: the page still shows what is known. */
const attempt = async (work, fallback = null) => {
  try {
    return await work();
  } catch (error) {
    log("billing_stripe_unreachable", { error: error.message }, "ERROR");
    return fallback;
  }
};

billing.get("/", async (c) => {
  const userId = c.get("user").id;
  await attempt(() => reconcileTopUps(userId));
  const account = await attempt(() => currentAccount(userId));
  const allowance = await allowanceOf(userId);
  return c.json({
    subscription: account?.status
      ? {
          status: account.status,
          active: allowance.subscribed,
          price_micro_usd: account.priceMicroUSD,
          renews_at: account.periodEnd,
          cancels: account.cancelAtPeriodEnd,
        }
      : null,
    period_percent: allowance.limit ? Math.min(100, (allowance.used / allowance.limit) * 100) : 0,
    topup_balance_micro_usd: toUserMicroUSD(allowance.topUpRemaining),
    card: await attempt(async () => {
      const card = await savedCard(account);
      return card && { brand: card.brand, last4: card.last4 };
    }),
    topup_amounts: amounts,
  });
});

billing.post("/checkout", async (c) => {
  // Back to the address the user is logged in at, if it is one of ours.
  const { origin, from } = await body(c);
  const url = await createCheckout(c.get("user"), env.webOrigins.includes(origin) ? origin : env.appOrigin, from);
  return c.json({ url });
});

billing.post("/portal", async (c) => {
  const { origin, from } = await body(c);
  const url = await createPortal(c.get("user").id, env.webOrigins.includes(origin) ? origin : env.appOrigin, from);
  return c.json({ url });
});

billing.post("/sync", async (c) => {
  await refreshAccount(c.get("user").id);
  return c.json({ ok: true });
});

billing.post("/checkout/confirm", async (c) => {
  const { session_id: sessionId } = await body(c);
  if (typeof sessionId !== "string" || !sessionId.startsWith("cs_")) {
    throw new BillingError(400, "invalid_request", "`session_id` is missing.");
  }
  await confirmCheckout(c.get("user").id, sessionId);
  return c.json({ ok: true });
});

billing.post("/topups", async (c) => {
  const { id, amount } = await body(c);
  const user = c.get("user");
  // The address they log in with now, not the one their customer was made with.
  return c.json(await createTopUp(user.id, id, amount, user.email));
});

// Ends the subscription and closes the account. The session is gone with it.
billing.post("/delete-account", async (c) => {
  await closeAccount(c.get("user").id);
  return c.json({ ok: true });
});
