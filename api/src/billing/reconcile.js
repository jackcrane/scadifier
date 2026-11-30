// Keeping up with Stripe without waiting to be told. Webhooks make this quicker,
// but nothing may depend on one arriving: what someone is about to be refused is
// checked first, and a sweep goes over everything else.
import { eq, isNotNull } from "drizzle-orm";
import { db } from "../db/index.js";
import { billingAccount, topUp } from "../db/billing-schema.js";
import { env } from "../env.js";
import { log } from "../telemetry/otel.js";
import { accountOf, allowanceOf, canSpend } from "./allowance.js";
import { idOf, stripe } from "./stripe.js";
import { syncCustomer } from "./subscriptions.js";
import { reconcileRefund, reconcileTopUps } from "./topups.js";

/** One thing that can't be settled now must not stop the rest. */
async function attempt(what, work) {
  try {
    await work();
  } catch (error) {
    log("billing_reconcile_failed", { what, error: error.message }, "ERROR");
  }
}

/** As `attempt`, but with Stripe out of reach there is no use going on: throws. */
async function step(what, work) {
  try {
    await work();
  } catch (error) {
    if (error.type === "StripeConnectionError") throw error;
    log("billing_reconcile_failed", { what, error: error.message }, "ERROR");
  }
}

/**
 * The allowance, after asking Stripe wherever the copy here might be costing the
 * user. If Stripe can't be reached, what is stored stands.
 */
export async function freshAllowance(userId) {
  const account = await accountOf(userId);
  if (!account?.customerId) return allowanceOf(userId);
  // A cycle that has run out has probably renewed. Until that is known, its
  // calls would be taken from what was topped up.
  const stale = Boolean(account.subscriptionId) && !(account.periodEnd > new Date());
  const sync = () => attempt(`customer ${account.customerId}`, () => syncCustomer(account.customerId));
  if (stale) await sync();
  const allowance = await allowanceOf(userId);
  if (canSpend(allowance)) return allowance;
  // About to refuse: a payment or a new subscription may have gone unnoticed.
  await attempt(`top-ups of ${userId}`, () => reconcileTopUps(userId));
  if (!stale) await sync();
  return allowanceOf(userId);
}

const day = 24 * 60 * 60;
// Refunds show as soon as they are made. A dispute can be won months later.
const refundWindow = 30 * day;
const disputeWindow = 180 * day;

async function everything() {
  const accounts = await db
    .select({ customerId: billingAccount.customerId })
    .from(billingAccount)
    .where(isNotNull(billingAccount.customerId));
  // New, renewed, cancelled and overdue subscriptions.
  for (const { customerId } of accounts) {
    await step(`customer ${customerId}`, () => syncCustomer(customerId));
  }

  const pending = await db.selectDistinct({ userId: topUp.userId }).from(topUp).where(eq(topUp.status, "pending"));
  for (const { userId } of pending) {
    await step(`top-ups of ${userId}`, () => reconcileTopUps(userId));
  }

  const since = (seconds) => ({ limit: 100, created: { gte: Math.floor(Date.now() / 1000) - seconds } });
  const charged = new Set();
  await step("refunds", async () => {
    for await (const refund of stripe().refunds.list(since(refundWindow))) charged.add(idOf(refund.payment_intent));
  });
  await step("disputes", async () => {
    for await (const dispute of stripe().disputes.list(since(disputeWindow))) charged.add(idOf(dispute.payment_intent));
  });
  for (const intent of charged) {
    if (intent) await step(`payment ${intent}`, () => reconcileRefund(intent));
  }
}

let running;

/** Brings every account up to date with Stripe. Asked twice at once, runs once. */
export function sweep() {
  running ??= everything()
    // The next sweep tries again.
    .catch((error) => log("billing_reconcile_failed", { what: "sweep", error: error.message }, "ERROR"))
    .finally(() => (running = undefined));
  return running;
}

/** Sweeps now and then for as long as the server runs. */
export function startSweeping(seconds = Number(process.env.BILLING_SWEEP_SECONDS || 600)) {
  const run = () => env.stripe.secretKey && attempt("sweep", sweep);
  setTimeout(run, 5_000).unref();
  setInterval(run, seconds * 1000).unref();
}
