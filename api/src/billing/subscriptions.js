// The subscription is Stripe's. Ours is a copy, made by asking Stripe what is true
// now rather than by applying events, so that events which arrive twice, late or
// out of order do no harm.
import { eq, sql } from "drizzle-orm";
import { db } from "../db/index.js";
import { billingAccount } from "../db/billing-schema.js";
import { env } from "../env.js";
import { accountOf, isSubscribed } from "./allowance.js";
import { microFromCents } from "./money.js";
import { BillingError, idOf, stripe } from "./stripe.js";

/** States in which a second subscription would charge someone twice. */
const ongoing = ["active", "trialing", "past_due", "unpaid", "paused"];

const date = (seconds) => (seconds ? new Date(seconds * 1000) : null);

/** Brings one customer's copy up to date. Returns it. */
export async function syncCustomer(customerId) {
  return db.transaction(async (tx) => {
    // One sync of a customer at a time, so an older answer can't overwrite a newer.
    await tx.execute(sql`select pg_advisory_xact_lock(hashtext(${`sync:${customerId}`}))`);
    const { data } = await stripe().subscriptions.list({ customer: customerId, status: "all", limit: 20 });
    const rank = (subscription) => {
      const place = ongoing.indexOf(subscription.status);
      return place === -1 ? ongoing.length : place;
    };
    const [current] = data.sort((a, b) => rank(a) - rank(b) || b.created - a.created);
    const item = current?.items.data[0];
    const [account] = await tx
      .update(billingAccount)
      .set({
        subscriptionId: current?.id ?? null,
        status: current?.status ?? null,
        priceMicroUSD: item ? microFromCents(item.price.unit_amount * (item.quantity ?? 1)) : null,
        periodStart: date(item?.current_period_start),
        periodEnd: date(item?.current_period_end),
        cancelAtPeriodEnd: current?.cancel_at_period_end ?? false,
      })
      .where(eq(billingAccount.customerId, customerId))
      .returning();
    return account ?? null;
  });
}

/** The user's Stripe customer, made the first time. */
export async function ensureCustomer(user) {
  await db.insert(billingAccount).values({ userId: user.id }).onConflictDoNothing();
  const account = await accountOf(user.id);
  if (account.customerId) return account.customerId;
  // The key makes two requests at once get the same customer.
  const customer = await stripe().customers.create(
    { email: user.email, name: user.name, metadata: { user_id: user.id } },
    { idempotencyKey: `customer-${user.id}` },
  );
  await db.update(billingAccount).set({ customerId: customer.id }).where(eq(billingAccount.userId, user.id));
  return customer.id;
}

/** Who is having a page made. Counts per process, as the agent's rate limit does. */
const starting = new Set();

/** A Stripe Checkout page that starts the subscription. Returns its address. */
export async function createCheckout(user, origin, leftTo) {
  // Two at once could each leave a page open, and both could be paid.
  if (starting.has(user.id)) throw new BillingError(409, "checkout_in_progress", "Checkout is already opening.");
  starting.add(user.id);
  try {
    return await openCheckout(user, origin, leftTo);
  } finally {
    starting.delete(user.id);
  }
}

async function openCheckout(user, origin, leftTo) {
  if (!env.stripe.priceId) throw new BillingError(503, "billing_unavailable", "No subscription price is set up.");
  const customer = await ensureCustomer(user);
  const account = await syncCustomer(customer);
  if (ongoing.includes(account.status)) {
    throw new BillingError(409, "already_subscribed", "You already have a subscription.");
  }
  // An earlier page left open could still be paid, giving two subscriptions.
  const open = await stripe().checkout.sessions.list({ customer, status: "open", limit: 20 });
  for (const session of open.data) await stripe().checkout.sessions.expire(session.id);

  const session = await stripe().checkout.sessions.create({
    // Configured in Checkout Studio.
    ui_mode: "hosted_page",
    billing_address_collection: "auto",
    phone_number_collection: { enabled: false },
    automatic_tax: { enabled: true },
    allow_promotion_codes: true,
    payment_method_collection: "always",
    submit_type: "auto",
    saved_payment_method_options: { payment_method_save: "enabled" },
    integration_identifier: "hosted_web_0001",
    origin_context: "web",
    // This app's own.
    mode: "subscription",
    line_items: [{ price: env.stripe.priceId, quantity: 1 }],
    customer,
    // Tax needs an address, which is kept for the top-ups' invoices too.
    customer_update: { address: "auto" },
    client_reference_id: user.id,
    success_url: `${origin}/account?checkout_session={CHECKOUT_SESSION_ID}#top-up`,
    // Back to where it was asked for, if that is not the usual place.
    cancel_url: `${origin}${leftTo === "welcome" ? "/welcome" : "/account#top-up"}`,
  });
  return session.url;
}

/** Makes the card a subscription was bought with the one top-ups charge. */
async function keepCard(customerId, subscriptionId) {
  const subscription = await stripe().subscriptions.retrieve(subscriptionId);
  const card = idOf(subscription.default_payment_method);
  if (card) await stripe().customers.update(customerId, { invoice_settings: { default_payment_method: card } });
}

export async function completeCheckout(session) {
  const customer = idOf(session.customer);
  if (!customer || session.mode !== "subscription") return;
  if (session.subscription) await keepCard(customer, idOf(session.subscription));
  await syncCustomer(customer);
}

/** For the return from Checkout, which may get here before the webhook does. */
export async function confirmCheckout(userId, sessionId) {
  const account = await accountOf(userId);
  const session = await stripe()
    .checkout.sessions.retrieve(sessionId)
    .catch((error) => {
      if (error.code !== "resource_missing") throw error;
      return null;
    });
  if (!session || !account?.customerId || idOf(session.customer) !== account.customerId) {
    throw new BillingError(404, "not_found", "No such payment.");
  }
  if (session.status === "complete") await completeCheckout(session);
}

/** The copy, refreshed unless it is of a subscription in a cycle still running. */
export async function currentAccount(userId) {
  const account = await accountOf(userId);
  if (!account?.customerId || isSubscribed(account)) return account;
  return syncCustomer(account.customerId);
}

/**
 * Where leaving the portal comes back to, by where it was opened from. `billing`
 * has the page ask what changed, rather than wait for a webhook.
 */
const portalReturns = {
  settings: "/account?billing=back#settings",
  usage: "/account?billing=back#top-up",
  // Usage as a page of its own, as the Mac app shows it.
  "usage-page": "/account#top-up",
};

/** Stripe's page for changing the card, seeing invoices or cancelling. */
export async function createPortal(userId, origin, from) {
  const account = await accountOf(userId);
  if (!account?.customerId || !account.subscriptionId) {
    throw new BillingError(409, "not_subscribed", "You don't have a subscription yet.");
  }
  const session = await stripe().billingPortal.sessions.create({
    customer: account.customerId,
    return_url: `${origin}${portalReturns[from] ?? "/account"}`,
  });
  return session.url;
}

/** Reads the user's subscription from Stripe now, as on return from the portal. */
export async function refreshAccount(userId) {
  const account = await accountOf(userId);
  if (account?.customerId) await syncCustomer(account.customerId);
}

/** The card top-ups are charged to, or `null`. */
export async function savedCard(account) {
  if (!account?.customerId) return null;
  const customer = await stripe().customers.retrieve(account.customerId, {
    expand: ["invoice_settings.default_payment_method"],
  });
  let method = customer.invoice_settings?.default_payment_method;
  if (!method) {
    const { data } = await stripe().paymentMethods.list({ customer: account.customerId, type: "card", limit: 1 });
    method = data[0];
  }
  return method?.card ? { id: method.id, brand: method.card.brand, last4: method.card.last4 } : null;
}
