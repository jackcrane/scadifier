import { createHash } from "node:crypto";
import { auth } from "../auth.js";

/** Requires the short-lived access token, and notes who it belongs to. */
export async function requireUser(c, next) {
  const [scheme, token] = (c.req.header("Authorization") || "").split(" ");
  let userId;
  if (scheme === "Bearer" && token) {
    const result = await auth.api.verifyJWT({ body: { token } }).catch(() => null);
    userId = result?.payload?.sub;
  }
  if (!userId) return fail(c, 401, "unauthorized", "Log in again.");
  c.set("userId", userId);
  await next();
}

export const hashUser = (userId) => createHash("sha256").update(userId).digest("hex");

export const fail = (c, status, type, message, extra = {}, headers) =>
  c.json({ type: "error", error: { type, message, ...extra } }, status, headers);
