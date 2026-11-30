import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import { after, before, beforeEach, describe, it } from "node:test";
import { eq } from "drizzle-orm";
import Stripe from "stripe";
import { startFakeStripe } from "./fake-stripe.js";
import { baseURL, startTestServer } from "./server.js";

const secret = "whsec_test_secret";
const appURL = "http://tunnel.example:9000";
const dollar = 1_000_000;

let server;
let fake;
let record;
let billingSchema;
let sweep;
let agentSchema;

before(async () => {
  fake = await startFakeStripe();
  Object.assign(process.env, {
    STRIPE_SK: "sk_test_fake",
    STRIPE_WHSEC: secret,
    STRIPE_PRICE_ID: "price_sub",
    STRIPE_API_BASE: fake.url,
    APP_URL: appURL,
    ANTHROPIC_API_KEY: "unused",
    // Nothing listens here: no test may reach the AI provider.
    ANTHROPIC_BASE_URL: "http://127.0.0.1:1",
  });
  server = await startTestServer();
  ({ record } = await import("../src/agent/ledger.js"));
  billingSchema = await import("../src/db/billing-schema.js");
  ({ sweep } = await import("../src/billing/reconcile.js"));
  agentSchema = await import("../src/db/agent-schema.js");
});
after(async () => {
  await server?.stop();
  fake?.stop();
});
beforeEach(() => {
  fake.pay = "succeed";
  fake.broken = null;
  fake.requests.length = 0;
});

let people = 0;
/** A new account, logged in as a browser is. */
async function person() {
  const email = `payer${++people}@example.com`;
  const response = await server.app.request(`${baseURL}/api/auth/sign-up/email`, {
    method: "POST",
    headers: { Origin: baseURL, "Content-Type": "application/json" },
    body: JSON.stringify({ name: "Payer", email, password: "correct horse battery" }),
  });
  const { token, user } = await response.json();
  const cookie = response.headers.getSetCookie().map((c) => c.split(";")[0]).join("; ");
  return { id: user.id, email, token, cookie };
}

async function call(who, path, body, { origin = baseURL, type = "application/json" } = {}) {
  const headers = { ...(who && { Cookie: who.cookie }), ...(origin && { Origin: origin }) };
  if (body !== undefined) headers["Content-Type"] = type;
  const response = await server.app.request(`${baseURL}/v1/billing${path}`, {
    method: body === undefined ? "GET" : "POST",
    headers,
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  return { status: response.status, data: await response.json() };
}

const summary = async (who) => (await call(who, "")).data;

async function webhook(type, object, { signedWith = secret, timestamp } = {}) {
  const payload = JSON.stringify({ id: `evt_${randomUUID()}`, object: "event", type, data: { object } });
  const signature = Stripe.webhooks.generateTestHeaderString({ payload, secret: signedWith, timestamp });
  const response = await server.app.request(`${baseURL}/api/stripe/webhook`, {
    method: "POST",
    headers: { "stripe-signature": signature, "content-type": "application/json" },
    body: payload,
  });
  return response.status;
}

async function accountRow(who) {
  const { billingAccount } = billingSchema;
  const [row] = await server.db.select().from(billingAccount).where(eq(billingAccount.userId, who.id));
  return row;
}

/** Someone who has been through Checkout. */
async function subscriber(options) {
  const who = await person();
  assert.equal((await call(who, "/checkout", { origin: baseURL })).status, 200);
  const customer = (await accountRow(who)).customerId;
  const subscription = fake.subscribe(customer, options);
  const session = [...fake.sessions.values()].find((s) => s.customer === customer);
  Object.assign(session, { status: "complete", subscription: subscription.id });
  assert.equal(await webhook("checkout.session.completed", session), 200);
  fake.requests.length = 0;
  return { ...who, customer, subscription, session };
}

/** A call to the model that cost this much at the provider. */
async function spend(who, providerMicro) {
  // Sonnet input is $2 per million tokens, so a token costs 2 micro-dollars.
  await record({
    userId: who.id,
    operation: "agent_turn",
    model: "claude-sonnet-5-5",
    usage: { input_tokens: providerMicro / 2 },
    status: 200,
  });
}

const buy = (who, amount, id = randomUUID()) => call(who, "/topups", { id, amount });

async function topUps(who) {
  const { topUp } = billingSchema;
  return server.db.select().from(topUp).where(eq(topUp.userId, who.id));
}

async function drawn(who) {
  const { usage } = agentSchema;
  const rows = await server.db.select().from(usage).where(eq(usage.userId, who.id));
  return rows.reduce((total, row) => total + row.topUpMicroUSD, 0);
}

/** Whether the agent would take another call. */
async function mayUseAssistant(who) {
  const issued = await server.app.request(`${baseURL}/api/auth/token`, { headers: { Authorization: `Bearer ${who.token}` } });
  const response = await server.app.request(`${baseURL}/v1/agent/messages`, {
    method: "POST",
    headers: { Authorization: `Bearer ${(await issued.json()).token}`, "Content-Type": "application/json" },
    body: JSON.stringify({
      model: "claude-haiku-5-5",
      max_tokens: 1,
      stream: true,
      messages: [{ role: "user", content: "hi" }],
    }),
  });
  // Past the limit check, the call finds no provider.
  if (response.status === 502) return true;
  assert.equal(response.status, 429);
  assert.equal((await response.json()).error.type, "quota_exceeded");
  return false;
}

describe("who may ask", () => {
  it("needs a login", async () => {
    assert.equal((await call(null, "")).status, 401);
    assert.equal((await call(null, "/topups", { id: randomUUID(), amount: 10 })).status, 401);
  });

  it("refuses a spending request from another site, without one, or not as JSON", async () => {
    const who = await subscriber();
    const body = { id: randomUUID(), amount: 10 };
    for (const options of [{ origin: "https://evil.example" }, { origin: null }, { type: "text/plain" }]) {
      assert.equal((await call(who, "/topups", body, options)).status, 403);
      assert.equal((await call(who, "/checkout", {}, options)).status, 403);
    }
    assert.equal(fake.calls("POST", /invoices|sessions/).length, 0);
  });
});

describe("checkout", () => {
  it("sends exactly what Checkout Studio configured", async () => {
    const who = await person();
    const { status, data } = await call(who, "/checkout", { origin: baseURL });
    assert.equal(status, 200);
    assert.match(data.url, /^https:\/\/checkout\.stripe\.test\//);
    const [{ params }] = fake.calls("POST", "/v1/checkout/sessions");
    const { customer } = params;
    assert.deepEqual(params, {
      ui_mode: "hosted_page",
      billing_address_collection: "auto",
      phone_number_collection: { enabled: "false" },
      automatic_tax: { enabled: "true" },
      allow_promotion_codes: "true",
      payment_method_collection: "always",
      submit_type: "auto",
      saved_payment_method_options: { payment_method_save: "enabled" },
      integration_identifier: "hosted_web_0001",
      origin_context: "web",
      mode: "subscription",
      line_items: [{ price: "price_sub", quantity: "1" }],
      customer,
      customer_update: { address: "auto" },
      client_reference_id: who.id,
      success_url: `${baseURL}/account?checkout_session={CHECKOUT_SESSION_ID}#top-up`,
      cancel_url: `${baseURL}/account#top-up`,
    });
    assert.equal((await accountRow(who)).customerId, customer);
  });

  it("returns to the address the user is at only if it is ours", async () => {
    for (const [asked, used] of [[appURL, appURL], ["https://evil.example", appURL], [undefined, appURL]]) {
      fake.requests.length = 0;
      await call(await person(), "/checkout", { origin: asked });
      assert.equal(fake.calls("POST", "/v1/checkout/sessions")[0].params.cancel_url, `${used}/account#top-up`);
    }
  });

  it("returns to the welcome step if left from there, and to no address given", async () => {
    for (const [from, path] of [["welcome", "/welcome"], ["https://evil.example", "/account#top-up"]]) {
      fake.requests.length = 0;
      await call(await person(), "/checkout", { origin: baseURL, from });
      assert.equal(fake.calls("POST", "/v1/checkout/sessions")[0].params.cancel_url, `${baseURL}${path}`);
    }
  });

  it("makes one customer, and leaves only the newest page open", async () => {
    const who = await person();
    const together = await Promise.all([1, 2, 3].map(() => call(who, "/checkout", {})));
    // However they overlap, each is served or told to wait.
    assert.ok(together.every((r) => r.status === 200 || r.data.error.type === "checkout_in_progress"));
    assert.ok(together.some((r) => r.status === 409));
    const pages = (customer) => [...fake.sessions.values()].filter((s) => s.customer === customer && s.status === "open");
    assert.equal(pages((await accountRow(who)).customerId).length, 1);
    assert.equal((await call(who, "/checkout", {})).status, 200);
    const customer = (await accountRow(who)).customerId;
    assert.equal([...fake.customers.values()].filter((c) => c.email === who.email).length, 1);
    const open = [...fake.sessions.values()].filter((s) => s.customer === customer && s.status === "open");
    assert.equal(open.length, 1);
  });

  it("will not sell a second subscription", async () => {
    for (const status of ["active", "trialing", "past_due", "unpaid"]) {
      const who = await subscriber({ status });
      const result = await call(who, "/checkout", {});
      assert.equal(result.status, 409, status);
      assert.equal(result.data.error.type, "already_subscribed");
    }
    const lapsed = await subscriber({ status: "canceled" });
    assert.equal((await call(lapsed, "/checkout", {})).status, 200);
  });

  it("says so when payments are not set up", async () => {
    delete process.env.STRIPE_PRICE_ID;
    const result = await call(await person(), "/checkout", {});
    process.env.STRIPE_PRICE_ID = "price_sub";
    assert.equal(result.status, 503);
  });

  it("is confirmed on return, before any webhook, and only by its owner", async () => {
    const who = await person();
    await call(who, "/checkout", {});
    const customer = (await accountRow(who)).customerId;
    const subscription = fake.subscribe(customer);
    const session = [...fake.sessions.values()].find((s) => s.customer === customer);
    Object.assign(session, { status: "complete", subscription: subscription.id });

    const other = await subscriber();
    assert.equal((await call(other, "/checkout/confirm", { session_id: session.id })).status, 404);
    assert.equal((await call(await person(), "/checkout/confirm", { session_id: session.id })).status, 404);
    assert.equal((await call(who, "/checkout/confirm", { session_id: "nonsense" })).status, 400);
    assert.equal((await call(who, "/checkout/confirm", { session_id: "cs_unknown" })).status, 404);

    assert.equal((await call(who, "/checkout/confirm", { session_id: session.id })).status, 200);
    assert.equal((await summary(who)).subscription.active, true);
    assert.equal(fake.customers.get(customer).invoice_settings.default_payment_method, subscription.default_payment_method);
  });
});

describe("the billing portal", () => {
  const open = (who, body = {}, options) => call(who, "/portal", body, options);

  it("opens for the user's own customer, and returns to where it was opened", async () => {
    const who = await subscriber();
    const returns = {
      settings: "/account?billing=back#settings",
      usage: "/account?billing=back#top-up",
      "usage-page": "/account#top-up",
      "https://evil.example": "/account",
    };
    for (const [from, path] of Object.entries(returns)) {
      fake.requests.length = 0;
      const result = await open(who, { origin: baseURL, from, customer: "cus_someone_else" });
      assert.equal(result.data.url, `https://billing.stripe.test/${who.customer}`);
      const [{ params }] = fake.calls("POST", "/v1/billing_portal/sessions");
      assert.deepEqual(params, { customer: who.customer, return_url: `${baseURL}${path}` });
    }
  });

  it("never returns to someone else's site", async () => {
    const who = await subscriber();
    await open(who, { origin: "https://evil.example" });
    const [{ params }] = fake.calls("POST", "/v1/billing_portal/sessions");
    assert.equal(params.return_url, `${appURL}/account`);
  });

  it("is there while a payment is overdue, to fix the card", async () => {
    assert.equal((await open(await subscriber({ status: "past_due" }))).status, 200);
  });

  it("is not for someone who never subscribed, a stranger or another site", async () => {
    const never = await person();
    assert.equal((await open(never)).status, 409);
    // Having started Checkout is not having subscribed.
    await call(never, "/checkout", {});
    assert.equal((await open(never)).status, 409);
    assert.equal((await open(null)).status, 401);
    assert.equal((await open(await subscriber(), {}, { origin: "https://evil.example" })).status, 403);
    assert.equal(fake.calls("POST", "/v1/billing_portal/sessions").length, 0);
  });

  it("shows what was changed there on return, with no webhook", async () => {
    const who = await subscriber();
    who.subscription.cancel_at_period_end = true;
    assert.equal((await summary(who)).subscription.cancels, false);
    assert.equal((await call(who, "/sync", {})).status, 200);
    assert.equal((await summary(who)).subscription.cancels, true);
  });
});

describe("webhooks", () => {
  it("believes only a signed, recent request", async () => {
    const who = await subscriber();
    who.subscription.status = "canceled";
    const object = who.subscription;
    assert.equal(await webhook("customer.subscription.deleted", object, { signedWith: "whsec_other" }), 400);
    assert.equal(await webhook("customer.subscription.deleted", object, { timestamp: 1000 }), 400);
    const unsigned = await server.app.request(`${baseURL}/api/stripe/webhook`, { method: "POST", body: "{}" });
    assert.equal(unsigned.status, 400);
    assert.equal((await accountRow(who)).status, "active");
    assert.equal(await webhook("customer.subscription.deleted", object), 200);
    assert.equal((await accountRow(who)).status, "canceled");
  });

  it("refuses everything with no signing secret", async () => {
    delete process.env.STRIPE_WHSEC;
    const status = await webhook("invoice.paid", {});
    process.env.STRIPE_WHSEC = secret;
    assert.equal(status, 503);
  });

  it("takes the state from Stripe, so a late or repeated event does no harm", async () => {
    const who = await subscriber();
    const before = structuredClone(who.subscription);
    who.subscription.status = "canceled";
    await webhook("customer.subscription.deleted", who.subscription);
    // The older "updated", arriving after.
    assert.equal(await webhook("customer.subscription.updated", before), 200);
    assert.equal(await webhook("customer.subscription.updated", before), 200);
    assert.equal((await accountRow(who)).status, "canceled");
  });

  it("asks for a retry when it could not act", async () => {
    const who = await subscriber();
    const { STRIPE_API_BASE: base } = process.env;
    process.env.STRIPE_API_BASE = "http://127.0.0.1:1";
    const status = await webhook("customer.subscription.updated", who.subscription);
    process.env.STRIPE_API_BASE = base;
    assert.equal(status, 500);
  });

  it("ignores events and customers it does not know", async () => {
    assert.equal(await webhook("product.created", {}), 200);
    assert.equal(await webhook("customer.subscription.updated", { customer: "cus_elsewhere" }), 200);
  });
});

describe("the subscription's allowance", () => {
  it("is nothing without a subscription", async () => {
    const who = await person();
    assert.equal(await mayUseAssistant(who), false);
    const found = await summary(who);
    assert.equal(found.subscription, null);
    assert.equal(found.card, null);
    assert.equal(found.topup_balance_micro_usd, 0);
  });

  it("is the price less a 40% margin: $3 of cost for $5", async () => {
    const who = await subscriber();
    await spend(who, 1.5 * dollar);
    assert.equal((await summary(who)).period_percent, 50);
    await spend(who, 1.5 * dollar - 2);
    assert.equal(await mayUseAssistant(who), true);
    await spend(who, 2);
    assert.equal(await mayUseAssistant(who), false);
    assert.equal((await summary(who)).period_percent, 100);
  });

  it("follows the tier Stripe has", async () => {
    const who = await subscriber({ amount: 2000 });
    await spend(who, 3 * dollar);
    assert.equal((await summary(who)).period_percent, 25);
    assert.equal((await summary(who)).subscription.price_micro_usd, 20 * dollar);
  });

  it("resets when the billing cycle does, not before", async () => {
    const start = Math.floor(Date.now() / 1000) - 20 * 24 * 60 * 60;
    const who = await subscriber({ start });
    await spend(who, 3 * dollar);
    assert.equal(await mayUseAssistant(who), false);

    await webhook("customer.subscription.updated", who.subscription);
    assert.equal(await mayUseAssistant(who), false);

    // The next cycle begins a second from now's usage.
    fake.renew(who.subscription, Math.floor(Date.now() / 1000) + 1);
    await webhook("invoice.paid", { customer: who.customer, metadata: {} });
    assert.equal(await mayUseAssistant(who), true);
    assert.equal((await summary(who)).period_percent, 0);
  });

  it("notices a new cycle even if the webhook never came", async () => {
    const day = 24 * 60 * 60;
    const now = Math.floor(Date.now() / 1000);
    const who = await subscriber({ start: now - 31 * day, end: now - day });
    fake.renew(who.subscription, now - day);
    // Asked of the assistant first: nothing else has looked since the renewal.
    assert.equal(await mayUseAssistant(who), true);
  });

  it("stops while payment is overdue or after cancelling", async () => {
    for (const status of ["past_due", "unpaid", "canceled", "incomplete", "paused"]) {
      const who = await subscriber();
      who.subscription.status = status;
      await webhook("customer.subscription.updated", who.subscription);
      assert.equal(await mayUseAssistant(who), false, status);
    }
  });

  it("forgives the overrun of the last call", async () => {
    const who = await subscriber();
    await spend(who, 5 * dollar);
    assert.equal(await drawn(who), 0);
    assert.equal((await summary(who)).period_percent, 100);
    fake.renew(who.subscription, Math.floor(Date.now() / 1000) + 1);
    await webhook("customer.subscription.updated", who.subscription);
    assert.equal((await summary(who)).period_percent, 0);
  });
});

describe("topping up", () => {
  it("charges the saved card once and adds what was bought", async () => {
    for (const amount of [10, 20, 50]) {
      const who = await subscriber();
      const result = await buy(who, amount);
      assert.deepEqual(result, { status: 200, data: { status: "paid" } });
      assert.equal((await summary(who)).topup_balance_micro_usd, amount * dollar);
      const [row] = await topUps(who);
      assert.equal(row.costMicroUSD, amount * dollar * 0.6);
      assert.ok(row.paymentIntentId);
    }
  });

  const receiptsTo = (row) => [...fake.charges.values()].find((c) => c.payment_intent === row.paymentIntentId).receipt_email;

  it("has Stripe email the receipt to the address they log in with", async () => {
    const who = await subscriber();
    const { user } = server.schema;
    const email = `moved${who.id}@example.com`.toLowerCase();
    await server.db.update(user).set({ email }).where(eq(user.id, who.id));
    await buy(who, 10);
    assert.equal(receiptsTo((await topUps(who))[0]), email);
    // Asked for before the card is charged.
    const order = fake.requests.map((r) => r.path);
    assert.ok(order.findIndex((p) => p.startsWith("/v1/payment_intents/")) < order.findIndex((p) => p.endsWith("/pay")));
  });

  it("sends the receipt of a payment the bank confirms later", async () => {
    const who = await subscriber();
    fake.pay = "action";
    await buy(who, 10);
    const [row] = await topUps(who);
    const invoice = fake.invoices.get(row.invoiceId);
    fake.settle(invoice);
    await webhook("invoice.paid", invoice);
    assert.equal(receiptsTo((await topUps(who))[0]), who.email);
  });

  it("asks for no receipt for a declined card, and charges even if asking fails", async () => {
    const who = await subscriber();
    fake.pay = "decline";
    await buy(who, 10);
    assert.equal([...fake.charges.values()].some((c) => c.receipt_email === who.email), false);

    fake.pay = "succeed";
    fake.broken = /^\/v1\/payment_intents\//;
    const result = await buy(who, 20);
    assert.equal(result.data.status, "paid");
    assert.equal((await summary(who)).topup_balance_micro_usd, 20 * dollar);
  });

  it("makes a taxed invoice for the amount and pays it with that card", async () => {
    const who = await subscriber();
    const id = randomUUID();
    await buy(who, 20, id);
    const [invoice] = fake.calls("POST", "/v1/invoices");
    assert.equal(invoice.params.customer, who.customer);
    assert.deepEqual(invoice.params.automatic_tax, { enabled: "true" });
    assert.equal(invoice.params.metadata.topup_id, id);
    assert.equal(invoice.params.pending_invoice_items_behavior, "exclude");
    assert.equal(invoice.params.discounts, "");
    assert.equal(invoice.key, `topup-${id}-invoice`);
    const [item] = fake.calls("POST", "/v1/invoiceitems");
    assert.equal(item.params.amount, "2000");
    assert.equal(item.params.currency, "usd");
    const [pay] = fake.calls("POST", /\/pay$/);
    assert.equal(pay.params.payment_method, who.subscription.default_payment_method);
    assert.equal(pay.key, `topup-${id}-pay`);
  });

  it("offers only the three amounts", async () => {
    const who = await subscriber();
    for (const amount of [0, -10, 5, 15, 10.5, 100, "10", null, undefined]) {
      assert.equal((await buy(who, amount)).status, 400, String(amount));
    }
    assert.equal((await buy(who, 10, "not-a-uuid")).status, 400);
    assert.equal(fake.calls("POST", /invoices/).length, 0);
  });

  it("needs a saved card", async () => {
    const result = await buy(await person(), 10);
    assert.equal(result.status, 402);
    assert.equal(result.data.error.type, "no_payment_method");
    assert.equal(fake.calls("POST", /invoices/).length, 0);
  });

  it("charges once however often the same click is sent", async () => {
    const who = await subscriber();
    const id = randomUUID();
    const results = await Promise.all([buy(who, 10, id), buy(who, 10, id), buy(who, 10, id)]);
    results.push(await buy(who, 10, id));
    assert.equal(results.at(-1).data.status, "paid");
    assert.equal(fake.calls("POST", /\/pay$/).length, 1);
    assert.equal((await summary(who)).topup_balance_micro_usd, 10 * dollar);
  });

  it("lets one top-up through at a time", async () => {
    const who = await subscriber();
    const results = await Promise.all([buy(who, 10), buy(who, 20), buy(who, 50)]);
    assert.equal(results.filter((r) => r.status === 200).length >= 1, true);
    assert.ok(results.every((r) => r.status === 200 || r.data.error.type === "topup_in_progress"));
    const paid = (await topUps(who)).filter((row) => row.status === "paid");
    assert.equal(fake.calls("POST", /\/pay$/).length, paid.length);
  });

  it("allows another once the last is done", async () => {
    const who = await subscriber();
    await buy(who, 10);
    await buy(who, 10);
    assert.equal((await summary(who)).topup_balance_micro_usd, 20 * dollar);
  });

  it("does not let an id be reused by another user or for another amount", async () => {
    const who = await subscriber();
    const id = randomUUID();
    await buy(who, 10, id);
    assert.equal((await buy(await subscriber(), 10, id)).status, 404);
    assert.equal((await buy(who, 50, id)).status, 409);
    assert.equal((await summary(who)).topup_balance_micro_usd, 10 * dollar);
  });

  it("adds nothing when the card is declined, and closes the invoice", async () => {
    const who = await subscriber();
    const id = randomUUID();
    fake.pay = "decline";
    const result = await buy(who, 10, id);
    assert.deepEqual(result.data, { status: "declined", message: "Your card was declined." });
    assert.equal((await summary(who)).topup_balance_micro_usd, 0);
    const [row] = await topUps(who);
    assert.equal(row.status, "failed");
    assert.equal(fake.invoices.get(row.invoiceId).status, "void");
    // The same click stays failed; a new one can succeed.
    fake.pay = "succeed";
    assert.equal((await buy(who, 10, id)).data.status, "failed");
    assert.equal((await buy(who, 10)).data.status, "paid");
  });

  it("waits for the bank's confirmation, then credits once", async () => {
    const who = await subscriber();
    fake.pay = "action";
    const result = await buy(who, 50);
    assert.equal(result.data.status, "requires_action");
    assert.match(result.data.url, /^https:\/\/invoice\.stripe\.test\//);
    assert.equal((await summary(who)).topup_balance_micro_usd, 0);

    const [row] = await topUps(who);
    const invoice = fake.invoices.get(row.invoiceId);
    fake.settle(invoice);
    for (let i = 0; i < 3; i++) assert.equal(await webhook("invoice.paid", invoice), 200);
    assert.equal((await summary(who)).topup_balance_micro_usd, 50 * dollar);
  });

  it("credits a charge whose answer was lost", async () => {
    const who = await subscriber();
    fake.pay = "lost";
    const result = await buy(who, 20);
    assert.equal(result.data.status, "paid");
    assert.equal((await summary(who)).topup_balance_micro_usd, 20 * dollar);
    const [row] = await topUps(who);
    assert.equal([...fake.charges.values()].filter((c) => c.payment_intent === row.paymentIntentId).length, 1);
  });

  it("stays pending when Stripe can't be reached, until it is known", async () => {
    const who = await subscriber();
    const id = randomUUID();
    fake.pay = "unreachable";
    assert.equal((await buy(who, 10, id)).data.status, "pending");
    assert.equal((await summary(who)).topup_balance_micro_usd, 0);
    // Asking again reports; it does not charge again.
    const payments = fake.calls("POST", /\/pay$/).length;
    assert.equal((await buy(who, 10, id)).data.status, "pending");
    assert.equal(fake.calls("POST", /\/pay$/).length, payments);
    // It went through after all, and no webhook said so.
    const [row] = await topUps(who);
    fake.settle(fake.invoices.get(row.invoiceId));
    assert.equal((await summary(who)).topup_balance_micro_usd, 10 * dollar);
  });

  it("charges nothing if the invoice can't be made", async () => {
    for (const broken of [/^\/v1\/invoices$/, /^\/v1\/invoiceitems$/, /\/finalize$/]) {
      const who = await subscriber();
      fake.broken = broken;
      const result = await buy(who, 10);
      fake.broken = null;
      assert.equal(result.status, 502, String(broken));
      assert.equal((await topUps(who))[0].status, "failed");
      assert.equal(fake.calls("POST", /\/pay$/).length, 0);
    }
  });

  it("credits only the invoice it asked for", async () => {
    const who = await subscriber();
    fake.pay = "action";
    await buy(who, 10);
    const [row] = await topUps(who);
    const real = fake.invoices.get(row.invoiceId);

    const forged = { ...structuredClone(real), id: "in_forged", customer: "cus_other" };
    fake.invoices.set(forged.id, forged);
    fake.settle(forged);
    await webhook("invoice.paid", forged);

    const short = { ...structuredClone(real), id: "in_short", subtotal: 100, total: 100 };
    fake.invoices.set(short.id, short);
    fake.settle(short);
    await webhook("invoice.paid", short);

    // Claims to be paid, but Stripe says otherwise.
    await webhook("invoice.paid", { ...real, status: "paid" });
    assert.equal((await summary(who)).topup_balance_micro_usd, 0);
  });

  it("takes back refunds and disputes, and returns a dispute that is won", async () => {
    const who = await subscriber();
    await buy(who, 20);
    const [row] = await topUps(who);
    const charge = [...fake.charges.values()].find((c) => c.payment_intent === row.paymentIntentId);
    const balance = async () => (await summary(who)).topup_balance_micro_usd;

    charge.amount_refunded = 500;
    await webhook("charge.refunded", charge);
    await webhook("charge.refunded", charge);
    assert.equal(await balance(), 15 * dollar);

    charge.disputed = true;
    const dispute = { id: "dp_1", charge: charge.id, amount: 1500, status: "needs_response", payment_intent: charge.payment_intent };
    fake.disputes.push(dispute);
    await webhook("charge.dispute.created", dispute);
    assert.equal(await balance(), 0);

    dispute.status = "won";
    await webhook("charge.dispute.closed", dispute);
    assert.equal(await balance(), 15 * dollar);
  });
});

describe("spending top-ups", () => {
  it("uses the subscription first, and splits the call that crosses over", async () => {
    const who = await subscriber();
    await buy(who, 10);
    await spend(who, 2 * dollar);
    assert.equal(await drawn(who), 0);
    await spend(who, 2 * dollar);
    assert.equal(await drawn(who), 1 * dollar);
    // $6 of cost was bought for $10; $5 is left, shown as $8.33.
    assert.equal((await summary(who)).topup_balance_micro_usd, 8_333_333);
  });

  it("keeps what is unused across billing cycles", async () => {
    const who = await subscriber();
    await buy(who, 10);
    await spend(who, 3 * dollar);
    await spend(who, 1 * dollar);
    await new Promise((resolve) => setTimeout(resolve, 1100));
    fake.renew(who.subscription, Math.floor(Date.now() / 1000));
    await webhook("customer.subscription.updated", who.subscription);
    const after = await summary(who);
    assert.equal(after.period_percent, 0);
    assert.equal(after.topup_balance_micro_usd, Math.round((5 * dollar) / 0.6));
    // The new cycle's allowance comes first again.
    await spend(who, 1 * dollar);
    assert.equal(await drawn(who), 1 * dollar);
  });

  it("can be used up, and never goes below zero", async () => {
    const who = await subscriber();
    await buy(who, 10);
    await spend(who, 3 * dollar);
    await spend(who, 6 * dollar - 2);
    assert.equal(await mayUseAssistant(who), true);
    await spend(who, 1 * dollar);
    assert.equal(await drawn(who), 6 * dollar);
    assert.equal(await mayUseAssistant(who), false);
    assert.equal((await summary(who)).topup_balance_micro_usd, 0);
  });

  it("still works after the subscription ends", async () => {
    const who = await subscriber();
    await buy(who, 10);
    who.subscription.status = "canceled";
    await webhook("customer.subscription.deleted", who.subscription);
    assert.equal(await mayUseAssistant(who), true);
    await spend(who, 1 * dollar);
    assert.equal(await drawn(who), 1 * dollar);
  });

  it("is not spent twice by calls that finish together", async () => {
    const who = await subscriber();
    await buy(who, 10);
    // $12 of calls against $3 of allowance and $6 bought.
    await Promise.all(Array.from({ length: 12 }, () => spend(who, 1 * dollar)));
    assert.equal(await drawn(who), 6 * dollar);
    assert.equal((await summary(who)).topup_balance_micro_usd, 0);
  });

  it("is one user's alone", async () => {
    const who = await subscriber();
    const other = await subscriber();
    await buy(who, 10);
    await spend(other, 4 * dollar);
    assert.equal(await drawn(other), 0);
    assert.equal((await summary(who)).topup_balance_micro_usd, 10 * dollar);
    assert.equal((await summary(other)).topup_balance_micro_usd, 0);
  });
});

// No test below sends a webhook: whatever happens at Stripe must be found anyway.
describe("with webhooks never arriving", () => {
  const day = 24 * 60 * 60;
  const now = () => Math.floor(Date.now() / 1000);

  /** A subscriber whose Checkout and everything since were never reported. */
  async function unheard(options) {
    const who = await person();
    await call(who, "/checkout", {});
    const customer = (await accountRow(who)).customerId;
    const subscription = fake.subscribe(customer, options);
    Object.assign([...fake.sessions.values()].find((s) => s.customer === customer), { status: "complete" });
    return { ...who, customer, subscription };
  }

  async function agentUsage(who) {
    const issued = await server.app.request(`${baseURL}/api/auth/token`, { headers: { Authorization: `Bearer ${who.token}` } });
    const response = await server.app.request(`${baseURL}/v1/agent/usage`, {
      headers: { Authorization: `Bearer ${(await issued.json()).token}` },
    });
    return response.json();
  }

  const chargeOf = async (who) => {
    const [row] = await topUps(who);
    return [...fake.charges.values()].find((c) => c.payment_intent === row.paymentIntentId);
  };

  it("lets in someone who paid and never came back from Checkout", async () => {
    const who = await unheard();
    assert.equal(await mayUseAssistant(who), true);
    assert.equal((await accountRow(who)).status, "active");
  });

  it("finds that purchase by sweeping, too", async () => {
    const who = await unheard();
    await sweep();
    assert.equal((await accountRow(who)).status, "active");
  });

  it("opens a renewed cycle's allowance at the next call", async () => {
    const who = await unheard({ start: now() - 31 * day, end: now() - day });
    await sweep();
    assert.equal((await accountRow(who)).periodEnd < new Date(), true);
    fake.renew(who.subscription, now() - 60);
    assert.deepEqual(await agentUsage(who), { subscribed: true, period_percent: 0, topup_balance_micro_usd: 0 });
    assert.equal(await mayUseAssistant(who), true);
  });

  it("does not take a renewed cycle's calls from what was topped up", async () => {
    const who = await unheard();
    await sweep();
    await buy(who, 10);
    // The cycle runs out here, and Stripe renews it.
    const { billingAccount } = billingSchema;
    await server.db.update(billingAccount).set({ periodEnd: new Date(Date.now() - 1000) }).where(eq(billingAccount.userId, who.id));
    fake.renew(who.subscription, now() - 1);
    assert.equal(await mayUseAssistant(who), true);
    await spend(who, 1 * dollar);
    assert.equal(await drawn(who), 0);
  });

  it("notices a late card update before refusing", async () => {
    const who = await unheard({ status: "past_due" });
    assert.equal(await mayUseAssistant(who), false);
    who.subscription.status = "active";
    assert.equal(await mayUseAssistant(who), true);
  });

  it("notices a cancellation or a failed payment within the cycle", async () => {
    for (const status of ["canceled", "past_due", "unpaid", "paused"]) {
      const who = await unheard();
      assert.equal(await mayUseAssistant(who), true);
      who.subscription.status = status;
      await sweep();
      assert.equal(await mayUseAssistant(who), false, status);
    }
  });

  it("credits a payment confirmed later, at the next call that needs it", async () => {
    const who = await unheard({ status: "canceled" });
    fake.pay = "action";
    assert.equal((await buy(who, 10)).data.status, "requires_action");
    assert.equal(await mayUseAssistant(who), false);
    const [row] = await topUps(who);
    fake.settle(fake.invoices.get(row.invoiceId));
    assert.equal(await mayUseAssistant(who), true);
    assert.equal((await agentUsage(who)).topup_balance_micro_usd, 10 * dollar);
  });

  it("credits a payment confirmed later by sweeping, once", async () => {
    const who = await unheard();
    await sweep();
    fake.pay = "unreachable";
    await buy(who, 20);
    const [row] = await topUps(who);
    fake.settle(fake.invoices.get(row.invoiceId));
    await sweep();
    await sweep();
    assert.equal((await topUps(who))[0].status, "paid");
    assert.equal((await summary(who)).topup_balance_micro_usd, 20 * dollar);
  });

  it("keeps a top-up pending if its invoice can't be closed", async () => {
    const who = await unheard();
    await sweep();
    fake.pay = "decline";
    fake.broken = /\/void$/;
    assert.equal((await buy(who, 10)).data.status, "declined");
    fake.broken = null;
    const [row] = await topUps(who);
    assert.equal(row.status, "pending");
    // It could still be paid, and then it counts.
    fake.settle(fake.invoices.get(row.invoiceId));
    await sweep();
    assert.equal((await topUps(who))[0].status, "paid");
  });

  it("takes back refunds and disputes, and returns a dispute that is won", async () => {
    const who = await unheard();
    await sweep();
    await buy(who, 20);
    const charge = await chargeOf(who);
    const balance = async () => (await summary(who)).topup_balance_micro_usd;

    fake.refund(charge, 500);
    await sweep();
    await sweep();
    assert.equal(await balance(), 15 * dollar);
    const dispute = fake.dispute(charge, 1500);
    await sweep();
    assert.equal(await balance(), 0);
    dispute.status = "won";
    await sweep();
    assert.equal(await balance(), 15 * dollar);
  });

  it("goes on with the rest when one thing fails", async () => {
    const who = await unheard();
    await sweep();
    await buy(who, 10);
    fake.refund(await chargeOf(who), 1000);
    const later = await unheard();
    // An account Stripe will not answer about.
    const stuck = await person();
    const { billingAccount } = billingSchema;
    await server.db.insert(billingAccount).values({ userId: stuck.id, customerId: "cus_stuck" });
    const list = fake.subscriptions;
    fake.subscriptions = new Map([...list, ["bad", { customer: "cus_stuck", status: "active", items: null }]]);
    await sweep();
    fake.subscriptions = list;
    await server.db.delete(billingAccount).where(eq(billingAccount.userId, stuck.id));
    assert.equal((await accountRow(later)).status, "active");
    assert.equal((await summary(who)).topup_balance_micro_usd, 0);
  });

  it("answers from what it has when Stripe can't be reached", async () => {
    const subscribed = await unheard();
    await sweep();
    const lapsed = await unheard({ status: "canceled" });
    const { STRIPE_API_BASE: base } = process.env;
    process.env.STRIPE_API_BASE = "http://127.0.0.1:1";
    try {
      assert.equal(await mayUseAssistant(subscribed), true);
      assert.equal(await mayUseAssistant(lapsed), false);
      await sweep();
      assert.equal((await accountRow(subscribed)).status, "active");
    } finally {
      process.env.STRIPE_API_BASE = base;
    }
  });
});
