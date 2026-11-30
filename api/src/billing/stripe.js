import Stripe from "stripe";
import { env } from "../env.js";

let client;
let clientKey;

/** Made on first use, so the server runs without Stripe configured. */
export function stripe() {
  const { secretKey, apiBase } = env.stripe;
  if (!secretKey) throw new BillingError(503, "billing_unavailable", "Payments are not set up on this server.");
  if (clientKey !== `${secretKey} ${apiBase}`) {
    clientKey = `${secretKey} ${apiBase}`;
    // `apiBase` points the tests at a stand-in.
    const base = apiBase && new URL(apiBase);
    // The assistant's limit check can wait on these, so they don't wait long.
    const options = { timeout: 8_000, maxNetworkRetries: 1 };
    if (base) Object.assign(options, { host: base.hostname, port: base.port, protocol: "http" });
    client = new Stripe(secretKey, options);
  }
  return client;
}

/** A refusal whose message is fit to show the user. */
export class BillingError extends Error {
  constructor(status, type, message) {
    super(message);
    this.status = status;
    this.type = type;
  }
}

export const idOf = (value) => (typeof value === "string" ? value : (value?.id ?? null));
