import { passkey } from "@better-auth/passkey";
import { betterAuth } from "better-auth";
import { drizzleAdapter } from "better-auth/adapters/drizzle";
import { bearer, jwt } from "better-auth/plugins";
import { db } from "./db/index.js";
import * as schema from "./db/schema.js";
import { env } from "./env.js";

// Where a passkey may be used from. On this Mac that includes the web app's dev
// server (`npm start` in app/), which takes the next port when one is busy.
const { origin, hostname } = new URL(env.authUrl);
const passkeyOrigins =
  hostname === "localhost" ? [origin, ...[5173, 5174, 5175].map((port) => `http://localhost:${port}`)] : [origin];

export const auth = betterAuth({
  secret: env.authSecret,
  baseURL: env.authUrl,
  database: drizzleAdapter(db, { provider: "pg", schema }),
  emailAndPassword: { enabled: true },
  // No address is verified, as there is nothing to send mail with, so a change
  // takes effect at once.
  user: { changeEmail: { enabled: true, updateEmailWithoutVerification: true } },
  // Lasts 90 days from last use: a session in use is extended once a day.
  session: { expiresIn: 60 * 60 * 24 * 90, updateAge: 60 * 60 * 24 },
  // For the Mac app. Its session token is the refresh token: sent as a bearer
  // token, it gets short-lived JWT access tokens from /api/auth/token.
  plugins: [bearer(), jwt(), passkey({ rpName: "Scadifier", origin: passkeyOrigins })],
});
