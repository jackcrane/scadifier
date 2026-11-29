// Estimated cost, in whole micro-USD. Prices are micro-USD per million tokens,
// from https://platform.claude.com/docs/en/about-claude/pricing on the version date.

const rates = (input, output, write5m, write1h, read) => ({ input, output, write5m, write1h, read });

export const priceTable = {
  version: "2026-11-29",
  models: {
    "claude-opus-5-5": [{ rates: rates(4_000_000, 20_000_000, 5_000_000, 8_000_000, 200_000) }],
    "claude-sonnet-5-5": [{ rates: rates(2_000_000, 10_000_000, 2_500_000, 4_000_000, 100_000) }],
    // A prompt past 100K tokens is billed at the higher tier.
    "claude-haiku-5-5": [
      { upTo: 100_000, rates: rates(100_000, 500_000, 125_000, 200_000, 10_000) },
      { rates: rates(500_000, 2_500_000, 625_000, 1_000_000, 50_000) },
    ],
  },
};

/** The counts used for billing, from the `usage` objects of a response. */
export function tokenCounts(usage = {}) {
  const creation = usage.cache_creation_input_tokens || 0;
  const hour = usage.cache_creation?.ephemeral_1h_input_tokens || 0;
  return {
    input: usage.input_tokens || 0,
    output: usage.output_tokens || 0,
    cacheRead: usage.cache_read_input_tokens || 0,
    cacheCreation: creation,
    // Writes with no breakdown are the default, five minute kind.
    cacheCreation1h: Math.min(hour, creation),
  };
}

/** `null` for a model with no price: recorded, never guessed. */
export function costMicroUSD(model, usage) {
  const tiers = priceTable.models[model];
  if (!tiers) return null;
  const counts = tokenCounts(usage);
  // `input_tokens` leaves out what was read from or written to the cache.
  const prompt = counts.input + counts.cacheRead + counts.cacheCreation;
  const { rates: price } = tiers.find((tier) => tier.upTo === undefined || prompt <= tier.upTo);
  const parts = [
    [counts.input, price.input],
    [counts.output, price.output],
    [counts.cacheCreation - counts.cacheCreation1h, price.write5m],
    [counts.cacheCreation1h, price.write1h],
    [counts.cacheRead, price.read],
  ];
  const total = parts.reduce((sum, [tokens, rate]) => sum + BigInt(tokens) * BigInt(rate), 0n);
  return Number((total + 500_000n) / 1_000_000n);
}
