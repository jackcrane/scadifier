import assert from "node:assert/strict";
import { after, before, beforeEach, describe, it } from "node:test";
import { eq } from "drizzle-orm";
import { startFakeStripe } from "./fake-stripe.js";
import { baseURL, startTestServer } from "./server.js";

const password = "correct horse battery";
const appURL = "http://tunnel.example:9000";

let server;
let fake;
let billingSchema;
let authSchema;

before(async () => {
  fake = await startFakeStripe();
  Object.assign(process.env, {
    STRIPE_SK: "sk_test_fake",
    STRIPE_WHSEC: "whsec_test_secret",
    STRIPE_PRICE_ID: "price_sub",
    STRIPE_API_BASE: fake.url,
    APP_URL: appURL,
    ANTHROPIC_API_KEY: "unused",
    // Nothing listens here: no test may reach the AI provider.
    ANTHROPIC_BASE_URL: "http://127.0.0.1:1",
  });
  server = await startTestServer();
  billingSchema = await import("../src/db/billing-schema.js");
  authSchema = await import("../src/db/schema.js");
});
after(async () => {
  await server?.stop();
  fake?.stop();
});
beforeEach(() => {
  fake.broken = null;
  fake.requests.length = 0;
});

let people = 0;
/** A new account, logged in as a browser is. */
async function person() {
  const email = `closer${++people}@example.com`;
  const response = await signUp(email);
  const { token, user } = await response.json();
  const cookie = response.headers.getSetCookie().map((c) => c.split(";")[0]).join("; ");
  return { id: user.id, email, token, cookie };
}

const signUp = (email) =>
  server.app.request(`${baseURL}/api/auth/sign-up/email`, {
    method: "POST",
    headers: { Origin: baseURL, "Content-Type": "application/json" },
    body: JSON.stringify({ name: "Closer", email, password }),
  });

const signIn = (email, secret = password) =>
  server.app.request(`${baseURL}/api/auth/sign-in/email`, {
    method: "POST",
    headers: { Origin: baseURL, "Content-Type": "application/json" },
    body: JSON.stringify({ email, password: secret }),
  });

/** Asks the server with the account's cookie. `origin` is the site asking. */
function call(who, path, { origin = baseURL, cookie = who?.cookie } = {}) {
  const headers = { Origin: origin, "Content-Type": "application/json" };
  if (cookie) headers.Cookie = cookie;
  return server.app.request(`${baseURL}/v1/billing${path}`, { method: "POST", headers, body: "{}" });
}

const closeAccount = (who, options) => call(who, "/delete-account", options);

async function sessionAlive(token) {
  const response = await server.app.request(`${baseURL}/api/auth/get-session`, {
    headers: { Authorization: `Bearer ${token}` },
  });
  return Boolean((await response.json())?.user);
}

async function userRow(who) {
  const [row] = await server.db.select().from(authSchema.user).where(eq(authSchema.user.id, who.id));
  return row;
}

async function accountRow(who) {
  const { billingAccount } = billingSchema;
  const [row] = await server.db.select().from(billingAccount).where(eq(billingAccount.userId, who.id));
  return row;
}

/** Someone with a live subscription, as Checkout leaves them. */
async function subscriber(options = {}) {
  const who = await person();
  assert.equal((await call(who, "/checkout", { origin: baseURL, cookie: who.cookie })).status, 200);
  const customer = (await accountRow(who)).customerId;
  const subscription = fake.subscribe(customer, options);
  const session = [...fake.sessions.values()].find((s) => s.customer === customer);
  Object.assign(session, { status: "complete", subscription: subscription.id });
  // The return from Checkout is what files the subscription on our side.
  const { billingAccount } = billingSchema;
  await server.db
    .update(billingAccount)
    .set({ subscriptionId: subscription.id, status: subscription.status, cancelAtPeriodEnd: false })
    .where(eq(billingAccount.userId, who.id));
  fake.requests.length = 0;
  return { ...who, customer, subscription };
}

describe("closing an account", () => {
  it("needs a login", async () => {
    const response = await closeAccount(null, { cookie: "" });
    assert.equal(response.status, 401);
  });

  it("refuses a request from another site", async () => {
    const who = await person();
    const response = await closeAccount(who, { origin: "http://evil.example" });
    assert.equal(response.status, 403);
    assert.equal((await userRow(who)).deletedAt, null);
  });

  it("ends an active subscription at once, with nothing refunded", async () => {
    const who = await subscriber({ status: "active" });
    const response = await closeAccount(who);
    assert.equal(response.status, 200);

    const cancels = fake.calls("DELETE", `/v1/subscriptions/${who.subscription.id}`);
    assert.equal(cancels.length, 1);
    assert.equal(fake.subscriptions.get(who.subscription.id).status, "canceled");
    assert.equal(fake.refunds.length, 0);
  });

  it("does not cancel a subscription that is already over", async () => {
    const who = await subscriber({ status: "canceled" });
    assert.equal((await closeAccount(who)).status, 200);
    assert.equal(fake.calls("DELETE", `/v1/subscriptions/${who.subscription.id}`).length, 0);
  });

  it("keeps the user row, marked closed, and logs every session out", async () => {
    const who = await person();
    const other = await signIn(who.email);
    const otherToken = (await other.json()).token;
    assert.equal(await sessionAlive(who.token), true);
    assert.equal(await sessionAlive(otherToken), true);

    assert.equal((await closeAccount(who)).status, 200);

    const row = await userRow(who);
    assert.ok(row, "the row is kept");
    assert.ok(row.deletedAt instanceof Date, "marked with when it was closed");
    assert.equal(await sessionAlive(who.token), false);
    assert.equal(await sessionAlive(otherToken), false);
  });

  it("stops the user logging in again with the right password", async () => {
    const who = await person();
    assert.equal((await closeAccount(who)).status, 200);
    const response = await signIn(who.email);
    assert.notEqual(response.status, 200);
  });

  it("keeps the email taken, so it cannot be registered again", async () => {
    const who = await person();
    assert.equal((await closeAccount(who)).status, 200);
    const response = await signUp(who.email);
    assert.notEqual(response.status, 200);
  });

  it("leaves the account open when Stripe cannot cancel", async () => {
    const who = await subscriber({ status: "active" });
    fake.broken = new RegExp(`/v1/subscriptions/${who.subscription.id}$`);
    const response = await closeAccount(who);
    assert.equal(response.status, 500);

    assert.equal((await userRow(who)).deletedAt, null);
    assert.equal(await sessionAlive(who.token), true);
    assert.equal((await signIn(who.email)).status, 200);
    fake.broken = null;
  });

  it("refuses a second close, as the session is gone", async () => {
    const who = await subscriber({ status: "active" });
    assert.equal((await closeAccount(who)).status, 200);
    // The session is gone, so a second request is refused before it reaches Stripe.
    fake.requests.length = 0;
    assert.equal((await closeAccount(who)).status, 401);
    assert.equal(fake.calls("DELETE", /^\/v1\/subscriptions\//).length, 0);
  });
});
