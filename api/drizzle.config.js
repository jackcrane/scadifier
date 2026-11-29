import { defineConfig } from "drizzle-kit";

export default defineConfig({
  dialect: "postgresql",
  schema: ["./src/db/schema.js", "./src/db/agent-schema.js"],
  out: "./drizzle",
});
