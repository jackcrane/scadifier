// The app on a database of its own, created for one test file and dropped after.
import { execFileSync } from "node:child_process";
import { randomBytes } from "node:crypto";
import { fileURLToPath } from "node:url";
import pg from "pg";

export const baseURL = "http://localhost:3000";

export async function startTestServer() {
  const adminURL = process.env.TEST_DATABASE_URL || "postgres://localhost:5432/postgres";
  const name = `scadifier_test_${randomBytes(6).toString("hex")}`;
  const databaseURL = new URL(adminURL);
  databaseURL.pathname = `/${name}`;

  async function admin(statement) {
    const client = new pg.Client({ connectionString: adminURL });
    await client.connect();
    try {
      await client.query(statement);
    } finally {
      await client.end();
    }
  }

  await admin(`CREATE DATABASE ${name}`);

  // Set before the app is imported, and never read from .env.
  Object.assign(process.env, {
    DATABASE_URL: databaseURL.href,
    BETTER_AUTH_SECRET: randomBytes(32).toString("base64"),
    BETTER_AUTH_URL: baseURL,
  });
  execFileSync(process.execPath, [fileURLToPath(new URL("../src/db/migrate.js", import.meta.url))]);

  const { app } = await import("../src/app.js");
  const { db } = await import("../src/db/index.js");
  const schema = await import("../src/db/schema.js");

  return {
    app,
    db,
    schema,
    async stop() {
      await db.$client.end();
      await admin(`DROP DATABASE ${name} WITH (FORCE)`);
    },
  };
}
