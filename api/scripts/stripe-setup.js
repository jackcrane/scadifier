// Points a Stripe webhook at this server and writes its signing secret to .env.
// Run: npm run stripe:setup -- http://your.public.address
import { readFileSync, writeFileSync } from "node:fs";
import Stripe from "stripe";
import { handlers } from "../src/billing/webhooks.js";

const envFile = new URL("../.env", import.meta.url);
const { STRIPE_SK: key, STRIPE_PRICE_ID: price } = process.env;
const address = process.argv[2] || process.env.APP_URL;
if (!key) throw new Error("Set STRIPE_SK in .env first.");
if (!key.startsWith("sk_test_")) throw new Error("This script is for test mode. Set up live webhooks in the Dashboard.");
if (!address) throw new Error("Give the server's public address: npm run stripe:setup -- http://…");
if (!price) throw new Error("Set STRIPE_PRICE_ID in .env to the subscription's price first.");

const origin = new URL(address).origin;
const url = `${origin}/api/stripe/webhook`;
const stripe = new Stripe(key);

const found = await stripe.prices.retrieve(price);
if (!found.active || !found.recurring) throw new Error(`${price} is not an active recurring price.`);

// The secret is only told when an endpoint is made, so one at this address is replaced.
const { data } = await stripe.webhookEndpoints.list({ limit: 100 });
for (const endpoint of data.filter((entry) => entry.url === url)) await stripe.webhookEndpoints.del(endpoint.id);
const endpoint = await stripe.webhookEndpoints.create({ url, enabled_events: Object.keys(handlers) });

let text = readFileSync(envFile, "utf8");
for (const [name, value] of [["STRIPE_WHSEC", endpoint.secret], ["APP_URL", origin]]) {
  const line = new RegExp(`^${name}=.*$`, "m");
  text = line.test(text) ? text.replace(line, `${name}=${value}`) : `${text.replace(/\n*$/, "\n")}${name}=${value}\n`;
}
writeFileSync(envFile, text);
console.log(`Webhook ${endpoint.id} now points at ${url}. Restart the server to read the new .env.`);
process.exit(0);
