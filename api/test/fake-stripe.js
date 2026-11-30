// A stand-in for the parts of Stripe's API the server uses. It answers as the
// real one was seen to in test mode: a declined or unconfirmed card makes
// `pay` fail and leaves the invoice open, and a repeated idempotency key gets the
// first answer again.
import { createServer } from "node:http";

const now = () => Math.floor(Date.now() / 1000);
const month = 30 * 24 * 60 * 60;

/** `a[b][0][c]=1`, as the SDK sends it, to an object. */
function parse(text) {
  const result = {};
  for (const [name, value] of new URLSearchParams(text)) {
    const path = name.replace(/\]/g, "").split("[");
    let node = result;
    path.slice(0, -1).forEach((key, i) => (node = node[key] ??= /^\d+$/.test(path[i + 1]) ? [] : {}));
    node[path.at(-1)] = value;
  }
  return result;
}

class StripeError extends Error {
  constructor(status, body) {
    super(body.message);
    this.status = status;
    this.body = body;
  }
}
const missing = () => new StripeError(404, { type: "invalid_request_error", code: "resource_missing", message: "No such object" });
const list = (data) => ({ object: "list", data, has_more: false });

export async function startFakeStripe() {
  let count = 0;
  const id = (prefix) => `${prefix}_${++count}`;
  const fake = {
    customers: new Map(),
    subscriptions: new Map(),
    sessions: new Map(),
    invoices: new Map(),
    intents: new Map(),
    charges: new Map(),
    disputes: [],
    refunds: [],
    cards: new Map(),
    /** Every request, as `{ method, path, params, key }`. */
    requests: [],
    /** What `pay` does: `succeed`, `decline`, `action`, `lost` (charged, no answer) or `unreachable`. */
    pay: "succeed",
    /** A path whose requests fail with a server error. */
    broken: null,

    calls(method, path) {
      return this.requests.filter((r) => r.method === method && (path instanceof RegExp ? path.test(r.path) : r.path === path));
    },

    subscribe(customerId, { status = "active", amount = 500, start = now() - 60, end, created = now() } = {}) {
      const card = this.addCard(customerId);
      const subscription = {
        id: id("sub"),
        object: "subscription",
        customer: customerId,
        status,
        created,
        cancel_at_period_end: false,
        default_payment_method: card.id,
        items: list([{ quantity: 1, price: { unit_amount: amount }, current_period_start: start, current_period_end: end ?? start + month }]),
      };
      this.subscriptions.set(subscription.id, subscription);
      return subscription;
    },

    /** Moves a subscription on to its next cycle, starting at `start`. */
    renew(subscription, start = now()) {
      Object.assign(subscription.items.data[0], { current_period_start: start, current_period_end: start + month });
    },

    addCard(customerId) {
      const card = { id: id("pm"), customer: customerId, type: "card", card: { brand: "visa", last4: "4242" } };
      this.cards.set(card.id, card);
      return card;
    },

    refund(charge, amount) {
      charge.amount_refunded += amount;
      this.refunds.push({ id: id("re"), charge: charge.id, payment_intent: charge.payment_intent, amount });
    },

    dispute(charge, amount) {
      charge.disputed = true;
      const dispute = { id: id("dp"), charge: charge.id, payment_intent: charge.payment_intent, amount, status: "needs_response" };
      this.disputes.push(dispute);
      return dispute;
    },

    /** Pays an invoice as Stripe does when the charge goes through. */
    settle(invoice) {
      const intent = invoice.payments.data[0]?.payment.payment_intent ?? id("pi");
      const charge = {
        id: id("ch"),
        object: "charge",
        payment_intent: intent,
        status: "succeeded",
        amount: invoice.total,
        amount_refunded: 0,
        disputed: false,
        // Where Stripe sends the receipt, when the charge succeeds.
        receipt_email: this.intents.get(intent)?.receipt_email ?? null,
      };
      this.charges.set(charge.id, charge);
      Object.assign(invoice, { status: "paid", amount_paid: invoice.total });
      invoice.payments = list([{ status: "paid", payment: { type: "payment_intent", payment_intent: intent } }]);
      return charge;
    },
  };

  const found = (map, key) => map.get(key) ?? (() => { throw missing(); })();

  const routes = [
    ["POST", /^\/v1\/customers$/, (p) => {
      const customer = { id: id("cus"), object: "customer", email: p.email, metadata: p.metadata, invoice_settings: { default_payment_method: null } };
      fake.customers.set(customer.id, customer);
      return customer;
    }],
    ["GET", /^\/v1\/customers\/([^/]+)$/, (p, key) => {
      const customer = found(fake.customers, key);
      const card = fake.cards.get(customer.invoice_settings.default_payment_method);
      return { ...customer, invoice_settings: { default_payment_method: card ?? null } };
    }],
    ["POST", /^\/v1\/customers\/([^/]+)$/, (p, key) => Object.assign(found(fake.customers, key), p)],
    ["GET", /^\/v1\/payment_methods$/, (p) => list([...fake.cards.values()].filter((c) => c.customer === p.customer))],
    ["GET", /^\/v1\/subscriptions$/, (p) => list([...fake.subscriptions.values()].filter((s) => s.customer === p.customer))],
    ["GET", /^\/v1\/subscriptions\/([^/]+)$/, (p, key) => found(fake.subscriptions, key)],
    // Cancelled at once: Stripe answers with the subscription as it now is.
    ["DELETE", /^\/v1\/subscriptions\/([^/]+)$/, (p, key) => Object.assign(found(fake.subscriptions, key), { status: "canceled" })],
    ["GET", /^\/v1\/checkout\/sessions$/, (p) =>
      list([...fake.sessions.values()].filter((s) => s.customer === p.customer && (!p.status || s.status === p.status)))],
    ["POST", /^\/v1\/checkout\/sessions$/, (p) => {
      const session = { id: id("cs"), object: "checkout.session", customer: p.customer, mode: p.mode, status: "open", subscription: null };
      session.url = `https://checkout.stripe.test/${session.id}`;
      fake.sessions.set(session.id, session);
      return session;
    }],
    ["GET", /^\/v1\/checkout\/sessions\/([^/]+)$/, (p, key) => found(fake.sessions, key)],
    ["POST", /^\/v1\/checkout\/sessions\/([^/]+)\/expire$/, (p, key) => Object.assign(found(fake.sessions, key), { status: "expired" })],
    ["POST", /^\/v1\/invoices$/, (p) => {
      const invoice = { id: id("in"), object: "invoice", customer: p.customer, metadata: p.metadata, status: "draft", subtotal: 0, total: 0, amount_paid: 0, payments: list([]) };
      invoice.hosted_invoice_url = `https://invoice.stripe.test/${invoice.id}`;
      fake.invoices.set(invoice.id, invoice);
      return invoice;
    }],
    ["POST", /^\/v1\/invoiceitems$/, (p) => {
      const invoice = found(fake.invoices, p.invoice);
      invoice.subtotal += Number(p.amount);
      invoice.total += Number(p.amount);
      return { id: id("ii"), object: "invoiceitem" };
    }],
    ["GET", /^\/v1\/invoices\/([^/]+)$/, (p, key) => found(fake.invoices, key)],
    ["POST", /^\/v1\/invoices\/([^/]+)\/finalize$/, (p, key) => {
      const intent = { id: id("pi"), object: "payment_intent", receipt_email: null };
      fake.intents.set(intent.id, intent);
      const payments = list([{ status: "open", payment: { type: "payment_intent", payment_intent: intent.id } }]);
      return Object.assign(found(fake.invoices, key), { status: "open", payments });
    }],
    ["POST", /^\/v1\/payment_intents\/([^/]+)$/, (p, key) => Object.assign(found(fake.intents, key), p)],
    ["POST", /^\/v1\/invoices\/([^/]+)\/void$/, (p, key) => {
      const invoice = found(fake.invoices, key);
      if (invoice.status === "paid") throw new StripeError(400, { type: "invalid_request_error", message: "Invoice is paid" });
      return Object.assign(invoice, { status: "void" });
    }],
    ["POST", /^\/v1\/invoices\/([^/]+)\/pay$/, (p, key) => {
      const invoice = found(fake.invoices, key);
      if (fake.pay === "decline") {
        throw new StripeError(402, { type: "card_error", code: "card_declined", message: "[req_abc123] Your card was declined." });
      }
      if (fake.pay === "action") {
        throw new StripeError(402, { type: "card_error", code: "invoice_payment_intent_requires_action", message: "Action needed." });
      }
      if (fake.pay === "unreachable") return null;
      if (invoice.status === "open") fake.settle(invoice);
      return fake.pay === "lost" ? null : invoice;
    }],
    ["GET", /^\/v1\/charges$/, (p) => list([...fake.charges.values()].filter((c) => c.payment_intent === p.payment_intent))],
    ["GET", /^\/v1\/disputes$/, (p) => list(fake.disputes.filter((d) => !p.charge || d.charge === p.charge))],
    ["GET", /^\/v1\/refunds$/, () => list(fake.refunds)],
    ["POST", /^\/v1\/billing_portal\/sessions$/, (p) => ({ id: id("bps"), url: `https://billing.stripe.test/${p.customer}` })],
  ];

  const answered = new Map();
  const server = createServer((request, response) => {
    let text = "";
    request.on("data", (chunk) => (text += chunk));
    request.on("end", () => {
      const url = new URL(request.url, "http://stripe");
      const params = { ...parse(url.search.slice(1)), ...parse(text) };
      const key = request.headers["idempotency-key"];
      fake.requests.push({ method: request.method, path: url.pathname, params, key });
      const send = (status, body) => {
        response.writeHead(status, { "content-type": "application/json", "stripe-should-retry": "false" });
        response.end(JSON.stringify(body));
      };
      if (fake.broken?.test(url.pathname) && (request.method === "POST" || request.method === "DELETE")) {
        return send(500, { error: { type: "api_error", message: "Broken" } });
      }
      if (key && answered.has(key)) return send(...answered.get(key));
      const route = routes.find(([method, path]) => method === request.method && path.test(url.pathname));
      let answer;
      try {
        if (!route) throw missing();
        const body = route[2](params, route[1].exec(url.pathname)[1]);
        // No answer at all: the connection is cut.
        if (body === null) return request.socket.destroy();
        answer = [200, structuredClone(body)];
      } catch (error) {
        if (!(error instanceof StripeError)) throw error;
        answer = [error.status, { error: error.body }];
      }
      if (key) answered.set(key, answer);
      send(...answer);
    });
  });
  // On every address, as the other tests' stand-ins are: bound to 127.0.0.1 alone
  // it could be given a port one of them has, and take their requests.
  await new Promise((resolve) => server.listen(0, resolve));
  fake.url = `http://127.0.0.1:${server.address().port}`;
  fake.stop = () => {
    server.closeAllConnections();
    server.close();
  };
  return fake;
}
