import assert from "node:assert/strict";
import { after, before, describe, it } from "node:test";
import { eq } from "drizzle-orm";
import { createLocalJWKSet, jwtVerify } from "jose";
import { baseURL, startTestServer } from "./server.js";

const day = 24 * 60 * 60 * 1000;
const password = "correct horse battery";

let server;
before(async () => {
  server = await startTestServer();
});
after(() => server?.stop());

function request(path, { body, token, cookie, origin = baseURL } = {}) {
  const headers = { Origin: origin };
  if (body) headers["Content-Type"] = "application/json";
  if (token) headers.Authorization = `Bearer ${token}`;
  if (cookie) headers.Cookie = cookie;
  return server.app.request(`${baseURL}${path}`, {
    method: body ? "POST" : "GET",
    headers,
    body: body && JSON.stringify(body),
  });
}

let accounts = 0;
async function signUp() {
  const email = `person${++accounts}@example.com`;
  const response = await request("/api/auth/sign-up/email", { body: { name: "Test Person", email, password } });
  assert.equal(response.status, 200);
  const { token, user } = await response.json();
  return { email, token, user, response };
}

const signIn = (email, secret = password) =>
  request("/api/auth/sign-in/email", { body: { email, password: secret } });

const cookieFrom = (response) => response.headers.getSetCookie().map((cookie) => cookie.split(";")[0]).join("; ");

async function sessionOf(token) {
  const response = await request("/api/auth/get-session", { token });
  assert.equal(response.status, 200);
  return response.json();
}

const setExpiry = (token, date) =>
  server.db.update(server.schema.session).set({ expiresAt: date }).where(eq(server.schema.session.token, token));

async function storedExpiry(token) {
  const { session } = server.schema;
  const [row] = await server.db.select().from(session).where(eq(session.token, token));
  return row?.expiresAt;
}

function assertDaysFromNow(date, days) {
  const actual = (new Date(date) - Date.now()) / day;
  assert.ok(Math.abs(actual - days) < 0.01, `expected ${days} days from now, got ${actual}`);
}

describe("pages", () => {
  // Needs the web app built: npm run build in app/.
  it("serves the web app at each of its pages", async () => {
    for (const path of ["/", "/login", "/register", "/welcome", "/account"]) {
      const response = await request(path);
      assert.equal(response.status, 200);
      assert.match(response.headers.get("content-type"), /text\/html/);
      assert.match(await response.text(), /id="root"/);
    }
  });

  it("answers the health check", async () => {
    assert.deepEqual(await (await request("/health")).json(), { ok: true });
  });
});

describe("sign up", () => {
  it("creates an account and a session", async () => {
    const { email, token, user, response } = await signUp();
    assert.ok(token);
    assert.equal(user.email, email);
    assert.match(cookieFrom(response), /session_token=/);
    assert.equal((await sessionOf(token)).user.email, email);
  });

  it("stores the password hashed", async () => {
    const { user } = await signUp();
    const { account } = server.schema;
    const [row] = await server.db.select().from(account).where(eq(account.userId, user.id));
    assert.ok(row.password);
    assert.ok(!row.password.includes(password));
  });

  it("refuses an email already in use", async () => {
    const { email } = await signUp();
    const response = await request("/api/auth/sign-up/email", { body: { name: "Other", email, password } });
    assert.equal(response.status, 422);
  });

  it("refuses a password under 8 characters", async () => {
    const response = await request("/api/auth/sign-up/email", {
      body: { name: "Short", email: "short@example.com", password: "1234567" },
    });
    assert.equal(response.status, 400);
  });
});

describe("sign in", () => {
  it("starts a new session with the right password", async () => {
    const { email, token } = await signUp();
    const response = await signIn(email);
    assert.equal(response.status, 200);
    const body = await response.json();
    assert.notEqual(body.token, token);
    assert.equal((await sessionOf(body.token)).user.email, email);
  });

  it("refuses a wrong password", async () => {
    const { email } = await signUp();
    assert.equal((await signIn(email, "wrong password")).status, 401);
  });

  it("refuses an unknown email", async () => {
    assert.equal((await signIn("nobody@example.com")).status, 401);
  });
});

describe("authorization", () => {
  it("has no session without a token", async () => {
    assert.equal(await (await request("/api/auth/get-session")).json(), null);
    assert.equal((await request("/api/auth/token")).status, 401);
  });

  it("rejects a made-up token", async () => {
    assert.equal(await sessionOf("made-up"), null);
    assert.equal((await request("/api/auth/token", { token: "made-up" })).status, 401);
  });

  it("rejects a token with a forged signature", async () => {
    const { token } = await signUp();
    assert.equal(await sessionOf(`${token}.forged`), null);
  });

  it("refuses a cookie request from another origin", async () => {
    const { token, response } = await signUp();
    const result = await request("/api/auth/sign-out", {
      body: {},
      cookie: cookieFrom(response),
      origin: "https://elsewhere.example",
    });
    assert.equal(result.status, 403);
    assert.ok(await sessionOf(token));
  });
});

describe("sign out", () => {
  it("ends that session only, as the Mac app asks for it", async () => {
    const { email, token } = await signUp();
    const other = (await (await signIn(email)).json()).token;

    assert.equal((await request("/api/auth/sign-out", { body: {}, token })).status, 200);

    assert.equal(await sessionOf(token), null);
    assert.equal((await request("/api/auth/token", { token })).status, 401);
    assert.ok(await sessionOf(other));
  });
});

describe("refresh token expiry", () => {
  it("starts out lasting 90 days", async () => {
    const { token } = await signUp();
    assertDaysFromNow((await sessionOf(token)).session.expiresAt, 90);
  });

  it("is not extended again within a day", async () => {
    const { token } = await signUp();
    const expiry = new Date(Date.now() + 89.5 * day);
    await setExpiry(token, expiry);
    await sessionOf(token);
    assert.equal((await storedExpiry(token)).getTime(), expiry.getTime());
  });

  it("is extended to 90 days when used after a day", async () => {
    const { token } = await signUp();
    await setExpiry(token, new Date(Date.now() + 88 * day));
    assertDaysFromNow((await sessionOf(token)).session.expiresAt, 90);
    assertDaysFromNow(await storedExpiry(token), 90);
  });

  it("is extended even when nearly expired", async () => {
    const { token } = await signUp();
    await setExpiry(token, new Date(Date.now() + 60 * 1000));
    await sessionOf(token);
    assertDaysFromNow(await storedExpiry(token), 90);
  });

  it("stops working once expired", async () => {
    const { token } = await signUp();
    await setExpiry(token, new Date(Date.now() - 1000));
    assert.equal((await request("/api/auth/token", { token })).status, 401);
    assert.equal(await sessionOf(token), null);
  });
});

describe("access token", () => {
  async function issue() {
    const { token, user } = await signUp();
    const response = await request("/api/auth/token", { token });
    assert.equal(response.status, 200);
    const jwks = createLocalJWKSet(await (await request("/api/auth/jwks")).json());
    return { accessToken: (await response.json()).token, jwks, user };
  }
  const expected = { issuer: baseURL, audience: baseURL };

  it("is signed by the server and names the user", async () => {
    const { accessToken, jwks, user } = await issue();
    const { payload } = await jwtVerify(accessToken, jwks, expected);
    assert.equal(payload.sub, user.id);
    assert.equal(payload.email, user.email);
  });

  it("lasts 15 minutes", async () => {
    const { accessToken, jwks } = await issue();
    const { payload } = await jwtVerify(accessToken, jwks, expected);
    assert.equal(payload.exp - payload.iat, 15 * 60);
    const later = new Date((payload.exp + 1) * 1000);
    await assert.rejects(jwtVerify(accessToken, jwks, { ...expected, currentDate: later }), { code: "ERR_JWT_EXPIRED" });
  });

  it("fails verification when altered", async () => {
    const { accessToken, jwks } = await issue();
    const [header, payload, signature] = accessToken.split(".");
    const claims = JSON.parse(Buffer.from(payload, "base64url"));
    const forged = Buffer.from(JSON.stringify({ ...claims, sub: "someone-else" })).toString("base64url");
    await assert.rejects(jwtVerify(`${header}.${forged}.${signature}`, jwks, expected));
  });
});
