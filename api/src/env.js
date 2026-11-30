function required(name) {
  const value = process.env[name];
  if (!value) throw new Error(`Missing environment variable ${name}`);
  return value;
}

const authUrl = required("BETTER_AUTH_URL");
const { origin, hostname } = new URL(authUrl);
/** Where the web app is opened from outside, if not at the API's own address. */
const appOrigin = process.env.APP_URL ? new URL(process.env.APP_URL).origin : origin;

export const env = {
  databaseUrl: required("DATABASE_URL"),
  authSecret: required("BETTER_AUTH_SECRET"),
  authUrl,
  appOrigin,
  // Our own pages. On this Mac that includes the web app's dev server (`npm
  // start` in app/), which takes the next port when one is busy.
  webOrigins: [
    ...new Set([
      origin,
      appOrigin,
      ...(hostname === "localhost" ? [5173, 5174, 5175].map((port) => `http://localhost:${port}`) : []),
    ]),
  ],
  // Read each time: the server runs without them, and the tests set them late.
  get stripe() {
    return {
      secretKey: process.env.STRIPE_SK || "",
      webhookSecret: process.env.STRIPE_WHSEC || "",
      priceId: process.env.STRIPE_PRICE_ID || "",
      apiBase: process.env.STRIPE_API_BASE || "",
    };
  },
  port: Number(process.env.PORT || 3000),
};
