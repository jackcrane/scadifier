// One click buys more usage: an invoice, charged at once to the saved card. Money
// is credited only when Stripe says the invoice is paid.
import { and, eq, gt, ne } from "drizzle-orm";
import { db } from "../db/index.js";
import { billingAccount, topUp } from "../db/billing-schema.js";
import { log } from "../telemetry/otel.js";
import { accountOf } from "./allowance.js";
import { microFromCents, toProviderMicroUSD } from "./money.js";
import { BillingError, idOf, stripe } from "./stripe.js";
import { savedCard } from "./subscriptions.js";

/** The amounts on offer, in dollars. */
export const amounts = [10, 20, 50];

/** How long an unfinished top-up keeps another from being started. */
const busyFor = 60_000;

const one = async (id) => (await db.select().from(topUp).where(eq(topUp.id, id)))[0] ?? null;

/**
 * Credits a paid invoice. Safe to call any number of times, from the request or
 * a webhook. Nothing is credited unless the invoice is what was asked for.
 */
export async function creditInvoice(invoiceId) {
  const invoice = await stripe().invoices.retrieve(invoiceId, { expand: ["payments"] });
  const id = invoice.metadata?.topup_id;
  if (!id || invoice.status !== "paid") return false;
  const row = await one(id);
  const account = row && (await accountOf(row.userId));
  if (!row || account?.customerId !== idOf(invoice.customer) || microFromCents(invoice.subtotal) !== row.amountMicroUSD) {
    log("topup_invoice_mismatch", { invoice: invoice.id, topup: id }, "ERROR");
    return false;
  }
  const payment = invoice.payments?.data.find((entry) => entry.status === "paid");
  await db
    .update(topUp)
    .set({
      status: "paid",
      invoiceId: invoice.id,
      paymentIntentId: idOf(payment?.payment.payment_intent),
      paidAt: new Date(),
    })
    .where(and(eq(topUp.id, id), ne(topUp.status, "paid")));
  return true;
}

const fail = (id) =>
  db
    .update(topUp)
    .set({ status: "failed" })
    .where(and(eq(topUp.id, id), ne(topUp.status, "paid")));

/**
 * Closes an invoice that will not be paid, unless it turns out it was: then
 * `false`. One that can't be closed stays pending, to be settled later.
 */
async function abandon(id, invoiceId) {
  if (invoiceId) {
    try {
      await stripe().invoices.voidInvoice(invoiceId);
    } catch (error) {
      if (await creditInvoice(invoiceId)) return false;
      log("topup_void_failed", { invoice: invoiceId, error: error.code ?? error.type }, "ERROR");
      return true;
    }
  }
  await fail(id);
  return true;
}

/** Where a top-up stands, asking Stripe if it is not settled. */
async function outcome(row) {
  if (row.status === "paid") return { status: "paid" };
  if (row.status === "failed") return { status: "failed" };
  if (!row.invoiceId) return { status: "pending" };
  const invoice = await stripe().invoices.retrieve(row.invoiceId);
  if (invoice.status === "paid" && (await creditInvoice(invoice.id))) return { status: "paid" };
  if (invoice.status === "void" || invoice.status === "uncollectible") {
    await fail(row.id);
    return { status: "failed" };
  }
  return { status: "pending", url: invoice.hosted_invoice_url };
}

/** Settles what a lost webhook or a dropped connection left unfinished. */
export async function reconcileTopUps(userId) {
  const pending = await db
    .select()
    .from(topUp)
    .where(and(eq(topUp.userId, userId), eq(topUp.status, "pending")));
  for (const row of pending) {
    if (row.invoiceId) await outcome(row);
    // Never reached Stripe's charge, and by now never will.
    else if (Date.now() - row.createdAt > 10 * busyFor) await fail(row.id);
  }
}

/** Writes the row that claims `id`, one top-up of a user's at a time. */
function claim(userId, id, amountMicroUSD) {
  return db.transaction(async (tx) => {
    await tx.select().from(billingAccount).where(eq(billingAccount.userId, userId)).for("update");
    const [existing] = await tx.select().from(topUp).where(eq(topUp.id, id));
    if (existing) {
      if (existing.userId !== userId) throw new BillingError(404, "not_found", "No such top-up.");
      return { existing };
    }
    const [busy] = await tx
      .select()
      .from(topUp)
      .where(
        and(eq(topUp.userId, userId), eq(topUp.status, "pending"), gt(topUp.createdAt, new Date(Date.now() - busyFor))),
      );
    if (busy) throw new BillingError(409, "topup_in_progress", "A top-up is already going through. Wait a minute.");
    await tx.insert(topUp).values({ id, userId, amountMicroUSD, costMicroUSD: toProviderMicroUSD(amountMicroUSD) });
    return {};
  });
}

/**
 * Has Stripe email a receipt when the invoice is paid, whatever the Dashboard's
 * email settings. A top-up goes ahead if this can't be arranged.
 */
async function askForReceipt(id, invoice, email) {
  const intent = idOf(invoice.payments?.data[0]?.payment.payment_intent);
  try {
    if (!intent) throw new Error("The invoice has no payment to put it on.");
    await stripe().paymentIntents.update(intent, { receipt_email: email });
  } catch (error) {
    log("topup_receipt_not_requested", { topup: id, error: error.code ?? error.message }, "ERROR");
  }
}

/**
 * Charges the saved card for `dollars` of usage. `id` names this click: asking
 * again with it reports on the first charge instead of making another.
 * Stripe emails the receipt to `email`. Resolves to `{ status }`: `paid`,
 * `pending`, `declined` or `requires_action`.
 */
export async function createTopUp(userId, id, dollars, email) {
  if (!amounts.includes(dollars)) throw new BillingError(400, "invalid_amount", "Choose one of the amounts offered.");
  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(id ?? "")) {
    throw new BillingError(400, "invalid_request", "`id` must be a UUID.");
  }
  const account = await accountOf(userId);
  const card = await savedCard(account);
  if (!card) throw new BillingError(402, "no_payment_method", "There's no saved card. Subscribe first.");

  const cents = dollars * 100;
  const { existing } = await claim(userId, id, microFromCents(cents));
  if (existing) {
    if (existing.amountMicroUSD !== microFromCents(cents)) {
      throw new BillingError(409, "id_reused", "That top-up was for another amount.");
    }
    return outcome(existing);
  }

  const key = (step) => ({ idempotencyKey: `topup-${id}-${step}` });
  let invoiceId;
  let finalized;
  try {
    const invoice = await stripe().invoices.create(
      {
        customer: account.customerId,
        collection_method: "charge_automatically",
        // Nothing is collected except by the call below.
        auto_advance: false,
        automatic_tax: { enabled: true },
        pending_invoice_items_behavior: "exclude",
        // No coupon of the customer's applies: all of what is bought is paid for.
        discounts: "",
        metadata: { topup_id: id, user_id: userId },
      },
      key("invoice"),
    );
    invoiceId = invoice.id;
    await db.update(topUp).set({ invoiceId }).where(eq(topUp.id, id));
    await stripe().invoiceItems.create(
      {
        customer: account.customerId,
        invoice: invoiceId,
        amount: cents,
        currency: "usd",
        description: `Scadifier usage top-up ($${dollars})`,
      },
      key("item"),
    );
    finalized = await stripe().invoices.finalizeInvoice(
      invoiceId,
      { auto_advance: false, expand: ["payments"] },
      key("finalize"),
    );
  } catch (error) {
    // No charge has been tried, so it is safe to give up.
    log("topup_setup_failed", { topup: id, error: error.code ?? error.type }, "ERROR");
    await abandon(id, invoiceId);
    throw new BillingError(502, "payment_unavailable", "The payment couldn't be started. You were not charged.");
  }

  // Asked for before the charge, so that one the bank confirms later has its
  // receipt too.
  await askForReceipt(id, finalized, email);

  try {
    await stripe().invoices.pay(invoiceId, { payment_method: card.id }, key("pay"));
  } catch (error) {
    if (error.code === "invoice_payment_intent_requires_action") {
      // The bank wants the user. Paying on Stripe's page credits it by webhook.
      const invoice = await stripe().invoices.retrieve(invoiceId);
      return { status: "requires_action", url: invoice.hosted_invoice_url };
    }
    if (error.type === "StripeCardError") {
      if (!(await abandon(id, invoiceId))) return { status: "paid" };
      // Stripe puts its request's id in front, which means nothing to the user.
      return { status: "declined", message: error.message.replace(/^\[req_\w+\]\s*/, "") };
    }
    // Whether the card was charged is unknown: leave it to be settled.
    log("topup_pay_unknown", { topup: id, error: error.code ?? error.type }, "ERROR");
  }
  return outcome(await one(id));
}

/** Takes back what a refund or a dispute took from the charge behind a top-up. */
export async function reconcileRefund(paymentIntentId) {
  const [row] = await db.select().from(topUp).where(eq(topUp.paymentIntentId, paymentIntentId));
  if (!row) return;
  const { data } = await stripe().charges.list({ payment_intent: paymentIntentId, limit: 10 });
  const charge = data.find((entry) => entry.status === "succeeded");
  if (!charge) return;
  const disputes = charge.disputed ? (await stripe().disputes.list({ charge: charge.id, limit: 10 })).data : [];
  const disputed = disputes
    .filter((dispute) => !["won", "warning_closed"].includes(dispute.status))
    .reduce((total, dispute) => total + dispute.amount, 0);
  const share = Math.min(1, (charge.amount_refunded + disputed) / charge.amount);
  await db
    .update(topUp)
    .set({ refundedCostMicroUSD: Math.round(row.costMicroUSD * share) })
    .where(eq(topUp.id, row.id));
}
