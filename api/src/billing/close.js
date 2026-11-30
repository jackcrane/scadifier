// Closing an account. Its subscription ends at once, and nothing already used or
// unused is refunded. The user row stays, marked closed, so its records and email
// remain; the sessions are removed so that nothing is logged in any more.
import { eq, sql } from "drizzle-orm";
import { db } from "../db/index.js";
import { session, user } from "../db/schema.js";
import { accountOf } from "./allowance.js";
import { stripe } from "./stripe.js";

// Subscriptions already over have nothing left to end.
const over = ["canceled", "incomplete_expired"];

export async function closeAccount(userId) {
  const account = await accountOf(userId);
  if (account?.subscriptionId) {
    const subscription = await stripe().subscriptions.retrieve(account.subscriptionId);
    // Cancelled now, not at the period's end, with no proration, so no part of it is refunded.
    if (!over.includes(subscription.status)) await stripe().subscriptions.cancel(subscription.id);
  }
  await db.transaction(async (tx) => {
    await tx.update(user).set({ deletedAt: sql`now()` }).where(eq(user.id, userId));
    await tx.delete(session).where(eq(session.userId, userId));
  });
}
