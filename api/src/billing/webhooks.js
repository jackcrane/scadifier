// What Stripe tells us. Only a signed request is believed, and each handler reads
// the current state from Stripe, so a repeat is harmless.
import { env } from "../env.js";
import { log } from "../telemetry/otel.js";
import { idOf, stripe } from "./stripe.js";
import { completeCheckout, syncCustomer } from "./subscriptions.js";
import { creditInvoice, reconcileRefund } from "./topups.js";

const sync = (object) => idOf(object.customer) && syncCustomer(idOf(object.customer));
const refund = (object) => object.payment_intent && reconcileRefund(idOf(object.payment_intent));

async function invoicePaid(invoice) {
  if (invoice.metadata?.topup_id) await creditInvoice(invoice.id);
  else await sync(invoice);
}

export const handlers = {
  "checkout.session.completed": completeCheckout,
  "checkout.session.async_payment_succeeded": completeCheckout,
  "customer.subscription.created": sync,
  "customer.subscription.updated": sync,
  "customer.subscription.deleted": sync,
  "customer.subscription.paused": sync,
  "customer.subscription.resumed": sync,
  "invoice.paid": invoicePaid,
  "invoice.payment_failed": (invoice) => !invoice.metadata?.topup_id && sync(invoice),
  "charge.refunded": refund,
  "charge.dispute.created": refund,
  "charge.dispute.closed": refund,
};

export async function webhook(c) {
  const { webhookSecret } = env.stripe;
  if (!webhookSecret) return c.json({ error: "Webhooks are not set up." }, 503);
  let event;
  try {
    // The signature is over the bytes as sent.
    const signature = c.req.header("stripe-signature") ?? "";
    event = await stripe().webhooks.constructEventAsync(await c.req.text(), signature, webhookSecret);
  } catch {
    return c.json({ error: "Bad signature." }, 400);
  }
  try {
    await handlers[event.type]?.(event.data.object);
  } catch (error) {
    // A failure answer makes Stripe send it again.
    log("webhook_failed", { event: event.id, type: event.type, error: error.message }, "ERROR");
    return c.json({ error: "Not handled." }, 500);
  }
  return c.json({ received: true });
}
