// What a user pays for. The agent's ledger (agent-schema.js) records the spending.
import { bigint, boolean, index, pgTable, text, timestamp } from "drizzle-orm/pg-core";
import { user } from "./schema.js";

const time = (name) => timestamp(name, { withTimezone: true });
const money = (name) => bigint(name, { mode: "number" });
const owner = () =>
  text("user_id")
    .notNull()
    .references(() => user.id, { onDelete: "cascade" });

/** One for each user who has started to pay. The subscription is a copy of Stripe's. */
export const billingAccount = pgTable("billing_account", {
  userId: owner().primaryKey(),
  customerId: text("stripe_customer_id").unique(),
  subscriptionId: text("stripe_subscription_id"),
  status: text("subscription_status"),
  /** What the subscription costs the user each cycle: their tier. */
  priceMicroUSD: money("price_micro_usd"),
  periodStart: time("period_start"),
  periodEnd: time("period_end"),
  cancelAtPeriodEnd: boolean("cancel_at_period_end").notNull().default(false),
});

/** Usage bought on top of the subscription. It does not expire. */
export const topUp = pgTable(
  "billing_topup",
  {
    /** Chosen by the page, so that asking twice charges once. */
    id: text("id").primaryKey(),
    userId: owner(),
    /** What was bought, in the user's dollars, before tax. */
    amountMicroUSD: money("amount_micro_usd").notNull(),
    /** The provider cost that pays for. */
    costMicroUSD: money("cost_micro_usd").notNull(),
    /** `pending`, `paid` or `failed`. Only `paid` counts. */
    status: text("status").notNull().default("pending"),
    /** How much of `costMicroUSD` a refund or dispute has taken back. */
    refundedCostMicroUSD: money("refunded_cost_micro_usd").notNull().default(0),
    invoiceId: text("stripe_invoice_id").unique(),
    paymentIntentId: text("stripe_payment_intent_id"),
    createdAt: time("created_at").notNull().defaultNow(),
    paidAt: time("paid_at"),
  },
  (table) => [index("billing_topup_user_idx").on(table.userId), index("billing_topup_intent_idx").on(table.paymentIntentId)],
);
