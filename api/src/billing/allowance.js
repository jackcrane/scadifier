// How much a user may still spend. The subscription's allowance resets with each
// billing cycle and is used first; what was topped up is used after it, and stays
// until used. Everything here is provider cost.
import { and, eq, gte, sql } from "drizzle-orm";
import { db } from "../db/index.js";
import { billingAccount, topUp } from "../db/billing-schema.js";
import { usage as ledger } from "../db/agent-schema.js";
import { toProviderMicroUSD } from "./money.js";

/** Subscription states that have paid for the current cycle, or are trying it. */
const entitled = new Set(["active", "trialing"]);

export const isSubscribed = (account, now = new Date()) =>
  Boolean(account && entitled.has(account.status) && account.periodEnd > now);

const sum = (expression) => sql`coalesce(sum(${expression}), 0)`;

export async function accountOf(userId, tx = db) {
  const [account] = await tx.select().from(billingAccount).where(eq(billingAccount.userId, userId));
  return account ?? null;
}

/** Bought and not yet used. Never below zero, though a refund of used money owes. */
async function topUpBalance(userId, tx) {
  const [bought] = await tx
    .select({ total: sum(sql`${topUp.costMicroUSD} - ${topUp.refundedCostMicroUSD}`) })
    .from(topUp)
    .where(and(eq(topUp.userId, userId), eq(topUp.status, "paid")));
  const [used] = await tx.select({ total: sum(ledger.topUpMicroUSD) }).from(ledger).where(eq(ledger.userId, userId));
  return Math.max(0, Number(bought.total) - Number(used.total));
}

export async function allowanceOf(userId, tx = db) {
  const account = await accountOf(userId, tx);
  const subscribed = isSubscribed(account);
  const limit = subscribed ? toProviderMicroUSD(account.priceMicroUSD) : 0;
  let used = 0;
  if (subscribed) {
    const [row] = await tx
      .select({ total: sum(sql`coalesce(${ledger.costMicroUSD}, 0) - ${ledger.topUpMicroUSD}`) })
      .from(ledger)
      .where(and(eq(ledger.userId, userId), gte(ledger.at, account.periodStart)));
    used = Number(row.total);
  }
  return {
    subscribed,
    limit,
    used,
    remaining: Math.max(0, limit - used),
    topUpRemaining: await topUpBalance(userId, tx),
  };
}

export const canSpend = ({ remaining, topUpRemaining }) => remaining > 0 || topUpRemaining > 0;

/**
 * How much of a call's cost comes out of what was topped up. A call's cost is only
 * known once it is over, so the last one may overrun: what neither source covers
 * is put on the cycle's allowance, and so is forgiven when that resets.
 *
 * Run inside `tx`: it holds the account until the call is written, so that calls
 * finishing together don't both spend the same money.
 */
export async function drawFromTopUp(userId, cost, tx) {
  await tx.select().from(billingAccount).where(eq(billingAccount.userId, userId)).for("update");
  const { remaining, topUpRemaining } = await allowanceOf(userId, tx);
  return Math.min(Math.max(0, cost - remaining), topUpRemaining);
}
