# Stripe integration

What is left to do, and how the integration works. Everything so far has been
run in test mode, in the "Scadifier sandbox".

## Before it works on your machine

1. **Restart the API with `npm run dev`** in `api/`. That runs the new migration
   (`0004_billing.sql`) and reads the new `.env` values. `npm start` skips the
   migration.
2. The sandbox webhook points at `http://bore.pub:14365/api/stripe/webhook`
   with the events below. For another address, run
   `npm run stripe:setup -- <address>` in `api/`.
3. Keep both the tunnel (`bore local 5174 …`) and `npm start` in `app/`
   running: the tunnel reaches the API through the dev server.
4. Subscribe your own account at `/account#top-up`. Until then the assistant
   refuses it.

Events to select: `checkout.session.completed`,
`checkout.session.async_payment_succeeded`, `customer.subscription.created`,
`customer.subscription.updated`, `customer.subscription.deleted`,
`customer.subscription.paused`, `customer.subscription.resumed`, `invoice.paid`,
`invoice.payment_failed`, `charge.refunded`, `charge.dispute.created`,
`charge.dispute.closed`.

## Values to replace

No placeholders remain in the code. These are test-mode values that must change
before going live, all in `api/.env` (see [api/.env.example](api/.env.example)):

| Name | Now | For live |
|------|-----|----------|
| `STRIPE_SK` | test secret key | live secret key, from a secret manager |
| `STRIPE_PRICE_ID` | `price_1UhRTJI0DSGSp0jZGQcTxghz` ($5 a month) | the live price |
| `STRIPE_WHSEC` | sandbox endpoint's secret | the live endpoint's secret |
| `APP_URL` | `http://bore.pub:14365` | the site's `https://` address |

`STRIPE_PK` is not read: Checkout is Stripe's own page. The "$5 a month" on the
subscribe button is written in
[app/src/pages/top-up-page.jsx](app/src/pages/top-up-page.jsx).

## Configured parameters

From Checkout Studio, in
[api/src/billing/subscriptions.js](api/src/billing/subscriptions.js):

| Parameter | Value |
|-----------|-------|
| `ui_mode` | `hosted_page` (the SDK is 23.x) |
| `billing_address_collection` | `auto` |
| `phone_number_collection` | `{ enabled: false }` |
| `automatic_tax` | `{ enabled: true }` |
| `allow_promotion_codes` | `true` |
| `payment_method_collection` | `always` |
| `submit_type` | `auto` |
| `saved_payment_method_options` | `{ payment_method_save: "enabled" }` |
| `integration_identifier` | `hosted_web_0001` |
| `origin_context` | `web` |

Set by the app: `mode: "subscription"`, `line_items`, `success_url`,
`cancel_url`, `customer`, `customer_update: { address: "auto" }` (tax needs the
address) and `client_reference_id`.

## How it works

- **Allowance.** A subscription allows provider cost up to its price less a 40%
  margin: $3 for $5. The price is read from Stripe, so other tiers need no code.
  Without an active or trialing subscription there is no allowance.
- **Reset.** Usage counts from the start of Stripe's current billing cycle.
- **Top-ups.** $10, $20 or $50, charged on confirming to the saved card as a one-off
  invoice, with tax if any is due. The amount before tax is what is added. They
  are spent after the subscription's allowance, never expire, and work even
  after a subscription ends.
- **Truth.** Money is credited only when Stripe says the invoice is paid, and
  the server always reads Stripe's current state, so repeated or out-of-order
  events are harmless.
- **Without webhooks.** Nothing depends on one arriving; they only make updates
  faster. Before refusing a call, or once a billing cycle has run out, the server
  asks Stripe. Every 10 minutes (`BILLING_SWEEP_SECONDS`) it also re-reads all
  subscriptions, unfinished top-ups, refunds from the last 30 days and disputes
  from the last 180. So a refund, dispute, cancellation or failed payment can
  take up to 10 minutes to show if its webhook is lost. The sweep asks about each
  customer in turn, which will need batching with many thousands of them.
- **Code.** [api/src/billing/](api/src/billing/), tables in
  [api/src/db/billing-schema.js](api/src/db/billing-schema.js).

## Decisions to check

- **Renewal grace.** Stripe starts the new cycle before it charges, about an
  hour later. The new allowance is usable in that hour; a failed charge then
  stops it.
- **Overrun.** A call's cost is only known afterwards, so the last one can go
  slightly over. The excess is forgiven at the next reset.
- **Promotion codes.** A discounted or free subscription gets the same allowance
  as a full-price one, because the allowance follows the price's list amount.
  Check your coupons, or turn `allow_promotion_codes` off.
- **Payment methods.** Checkout offers bank, Cash App, Klarna and Amazon Pay too,
  but one-click top-ups need a card. Limit the methods in the Dashboard if
  everyone should be able to top up.
- **Refunds and disputes** of a top-up take the usage back. If it was already
  spent, the next top-up covers the shortfall. Refunding a subscription does not
  end its allowance; cancel the subscription for that.

## Receipts and emails

Each top-up asks Stripe to email its receipt to the address the user logs in
with. This happens in live mode whatever the Dashboard's settings say. A sandbox
sends nothing, except to verified members of the Stripe team; use **Send
receipt** on a payment in the Dashboard to see one.

Receipts for the monthly subscription and emails about failed payments are not
asked for by the code: turn them on under
[email settings](https://dashboard.stripe.com/settings/emails).

The [billing portal](https://docs.stripe.com/customer-management) (Manage
billing) is configured in the sandbox, and needs the same for live mode.

## Not built

- Locks that hold across several API processes: the checkout one is per process.

## Testing

`npm test` in `api/` runs everything against a stand-in Stripe
([api/test/fake-stripe.js](api/test/fake-stripe.js)); it needs Postgres and no
keys. The billing tests are in
[api/test/billing.test.js](api/test/billing.test.js).

Test cards, with any future date and any CVC:

| Card | Result |
|------|--------|
| `4242 4242 4242 4242` | succeeds |
| `4000 0000 0000 0341` | saves, then declines when charged |
| `4000 0027 6000 3184` | asks for 3-D Secure |

To try renewals, use [test clocks](https://docs.stripe.com/billing/testing/test-clocks).

## Resources

- https://support.stripe.com
- https://docs.stripe.com/mcp
