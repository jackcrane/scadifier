import { randomUUID } from "node:crypto";
import { and, eq, sql } from "drizzle-orm";
import { db } from "../db/index.js";
import { log } from "../telemetry/otel.js";
import { thread, usage as ledger } from "../db/agent-schema.js";
import { canSpend, drawFromTopUp } from "../billing/allowance.js";
import { toUserMicroUSD } from "../billing/money.js";
import { freshAllowance } from "../billing/reconcile.js";
import { costMicroUSD, priceTable, tokenCounts } from "./pricing.js";

/** Whether there is any subscription allowance or top-up left to spend. */
export const overQuota = async (userId) => !canSpend(await freshAllowance(userId));

/** Writes one call to the ledger and its totals to the thread. Returns the figures. */
export async function record({ userId, threadId, runId, operation, model, usage, ...call }) {
  const counts = tokenCounts(usage);
  const cost = costMicroUSD(model, usage);
  if (cost === null) log("unknown_model_price", { model }, "ERROR");
  await db.transaction(async (tx) => {
    const topUpMicroUSD = await drawFromTopUp(userId, cost || 0, tx);
    await tx.insert(ledger).values({
      id: randomUUID(),
      userId,
      threadId,
      runId,
      operation,
      model,
      inputTokens: counts.input,
      outputTokens: counts.output,
      cacheCreationTokens: counts.cacheCreation,
      cacheReadTokens: counts.cacheRead,
      costMicroUSD: cost,
      priceTableVersion: priceTable.version,
      topUpMicroUSD,
      ...call,
    });
  });
  if (threadId) {
    const add = (column, amount) => sql`${column} + ${amount}`;
    await db
      .update(thread)
      .set({
        inputTokens: add(thread.inputTokens, counts.input),
        outputTokens: add(thread.outputTokens, counts.output),
        cacheReadTokens: add(thread.cacheReadTokens, counts.cacheRead),
        cacheWriteTokens: add(thread.cacheWriteTokens, counts.cacheCreation),
        costMicroUSD: add(thread.costMicroUSD, cost || 0),
      })
      .where(and(eq(thread.id, threadId), eq(thread.userId, userId)));
  }
  return {
    input_tokens: counts.input,
    output_tokens: counts.output,
    cache_creation_input_tokens: counts.cacheCreation,
    cache_read_input_tokens: counts.cacheRead,
    cost_micro_usd: toUserMicroUSD(cost),
    price_table_version: priceTable.version,
    upstream_request_id: call.upstreamRequestId ?? null,
  };
}
