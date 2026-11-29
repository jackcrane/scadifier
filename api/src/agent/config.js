// Everything about the agent that can change without an app release. Read from the
// environment on each call, so a limit or the kill switch can change in place.

const number = (name, fallback) => Number(process.env[name] || fallback);

export const config = {
  get anthropicKey() {
    return process.env.ANTHROPIC_API_KEY || "";
  },
  get anthropicURL() {
    return process.env.ANTHROPIC_BASE_URL || "https://api.anthropic.com";
  },
  get anthropicVersion() {
    return process.env.ANTHROPIC_VERSION || "2026-10-21";
  },
  /** The kill switch. */
  get disabled() {
    return process.env.AGENT_DISABLED === "true";
  },
  get maxOutputTokens() {
    return number("AGENT_MAX_OUTPUT_TOKENS", 32000);
  },
  get requestsPerMinute() {
    return number("AGENT_REQUESTS_PER_MINUTE", 60);
  },
  /** Estimated spend one user may reach in a calendar month. 20 USD unless set. */
  get monthlyQuotaMicroUSD() {
    return number("AGENT_MONTHLY_QUOTA_MICRO_USD", 20_000_000);
  },
  get imageQuotaBytes() {
    return number("AGENT_IMAGE_QUOTA_BYTES", 500 * 1024 * 1024);
  },
  titleModel: "claude-haiku-5-5",
  defaultModel: "claude-sonnet-5-5",
};

const adaptive = (effort) => ({ thinking: { type: "adaptive" }, output_config: { effort } });

/**
 * The models a user may choose. `thinking_levels` holds the request fields for each
 * setting the app offers, so the app never has to know model by model.
 */
export const models = [
  {
    id: "claude-opus-5-5",
    display_name: "Claude Opus 5.5",
    tier: "max",
    vision: true,
    context_window: 1_000_000,
    // Cannot be turned off on this model.
    thinking_levels: { standard: adaptive("medium"), deep: adaptive("high") },
  },
  {
    id: "claude-sonnet-5-5",
    display_name: "Claude Sonnet 5.5",
    tier: "balanced",
    vision: true,
    context_window: 1_000_000,
    thinking_levels: {
      off: { thinking: { type: "between_tools" }, output_config: { effort: "low" } },
      standard: adaptive("medium"),
      deep: adaptive("high"),
    },
  },
  {
    id: "claude-haiku-5-5",
    display_name: "Claude Haiku 5.5",
    tier: "fast",
    vision: true,
    context_window: 1_000_000,
    thinking_levels: {
      off: { thinking: { type: "disabled" }, output_config: { effort: "low" } },
      standard: adaptive("medium"),
      deep: adaptive("high"),
    },
  },
];

export const findModel = (id) => models.find((model) => model.id === id && model.vision);
