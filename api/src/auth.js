import { passkey } from "@better-auth/passkey";
import { betterAuth } from "better-auth";
import { drizzleAdapter } from "better-auth/adapters/drizzle";
import { bearer, jwt, oneTimeToken } from "better-auth/plugins";
import { db } from "./db/index.js";
import * as schema from "./db/schema.js";
import { env } from "./env.js";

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
  // token, it gets short-lived JWT access tokens from /api/auth/token. To open
  // a web page already logged in, it trades it for a one-time token, and that
  // for the session's cookie.
  plugins: [bearer(), jwt(), oneTimeToken({ storeToken: "hashed" }), passkey({ rpName: "Scadifier", origin: env.webOrigins })],
});
