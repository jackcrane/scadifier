// Spans, metrics and content for one call to the model.
import * as content from "../telemetry/content.js";
import { tools } from "../telemetry/names.js";
import { count, record, startSpan } from "../telemetry/otel.js";
import { priceTable, tokenCounts, costMicroUSD } from "./pricing.js";
import { hashUser } from "./auth.js";

/** Starts the `chat` span. Call before pictures are put into the messages. */
export function observeChat({ body, userId, threadId, runId, operation }) {
  const span = startSpan(`chat ${body.model}`, {
    kind: "client",
    attributes: {
      "gen_ai.operation.name": "chat",
      "gen_ai.provider.name": "anthropic",
      "gen_ai.request.model": body.model,
      "gen_ai.request.max_tokens": body.max_tokens,
      "gen_ai.conversation.id": threadId,
      "scadifier.run.id": runId,
      "scadifier.operation": operation,
      "scadifier.user.id": hashUser(userId),
    },
  });
  let images = 0;
  const model = { "gen_ai.request.model": body.model };
  if (content.mode() !== "off") {
    const manifest = content.manifest(body.messages);
    images = manifest.reduce((sum, entry) => sum + entry.image_count, 0);
    span.set({ "scadifier.request.manifest": JSON.stringify(manifest) });
    span.set({
      "scadifier.system_prompt.sha256": content.register("gen_ai.system_instructions", body.system, span, model),
      "scadifier.tools.sha256": content.register("gen_ai.tool.definitions", body.tools, span, model),
    });
    content.event("gen_ai.input.messages", content.delta(body.messages), span, model);
  }
  const started = Date.now();

  return {
    span,
    /** Records how the call ended, however it did. */
    finish({ status, usage, requestId, result = {}, errorType }) {
      const counts = tokenCounts(usage);
      const input = counts.input + counts.cacheRead + counts.cacheCreation;
      // The ledger keeps whole micro-dollars; telemetry reports dollars.
      const micro = costMicroUSD(body.model, usage);
      const cost = micro === null ? null : micro / 1_000_000;
      const labels = { "gen_ai.request.model": body.model, "gen_ai.operation.name": operation };
      span.set({
        "gen_ai.response.id": result.id,
        "gen_ai.response.model": result.model,
        "gen_ai.response.finish_reasons": result.stopReason ? [result.stopReason] : undefined,
        // As the conventions count it: everything read, cached or not.
        "gen_ai.usage.input_tokens": input,
        "gen_ai.usage.output_tokens": counts.output,
        "scadifier.usage.uncached_input_tokens": counts.input,
        "scadifier.usage.cache_read_tokens": counts.cacheRead,
        "scadifier.usage.cache_creation_tokens": counts.cacheCreation,
        "scadifier.cost.usd": cost ?? undefined,
        "scadifier.cost.estimated": true,
        "scadifier.price_table.version": priceTable.version,
        "scadifier.upstream.request_id": requestId,
        "scadifier.upstream.status": status,
        "scadifier.ttft_ms": result.firstTokenAt ? result.firstTokenAt - started : undefined,
        "scadifier.stream.complete": result.complete,
        "scadifier.usage.partial": !result.complete,
        "scadifier.thinking.dropped": result.dropped || undefined,
      });
      if (errorType) span.fail(errorType);
      if (result.content?.length) {
        content.event("gen_ai.output.messages", {
          role: "assistant",
          content: result.content.filter(Boolean),
          stop_reason: result.stopReason,
        }, span, { "gen_ai.request.model": body.model, "scadifier.stream.complete": result.complete });
      }

      record("gen_ai.client.token.usage", input, { ...labels, "gen_ai.token.type": "input" }, "{token}");
      record("gen_ai.client.token.usage", counts.output, { ...labels, "gen_ai.token.type": "output" }, "{token}");
      for (const [kind, tokens] of [["read", counts.cacheRead], ["creation", counts.cacheCreation], ["uncached_input", counts.input]]) {
        count("scadifier.tokens.cache", tokens, { "gen_ai.request.model": body.model, kind });
      }
      if (cost !== null) count("scadifier.cost.usd", cost, { "gen_ai.request.model": body.model, "gen_ai.operation.name": operation }, "USD");
      // Every call the model asked for, whether or not the app went on to run it.
      for (const block of result.content || []) {
        if (block?.type !== "tool_use") continue;
        const tool = tools.has(block.name) ? block.name : "unknown";
        count("scadifier.tool.requests", 1, { tool, "gen_ai.request.model": body.model });
      }
      record("gen_ai.client.operation.duration", (Date.now() - started) / 1000, { ...labels, status, "error.type": errorType }, "s");
      if (result.firstTokenAt) record("scadifier.llm.ttft", (result.firstTokenAt - started) / 1000, { "gen_ai.request.model": body.model }, "s");
      record("scadifier.llm.request.input_tokens", input, { "gen_ai.request.model": body.model }, "{token}");
      record("scadifier.llm.images_per_request", images, { "gen_ai.request.model": body.model });
      span.end();
    },
  };
}
