import { defineConfig } from "vite";

const api = "http://localhost:3000";

// In development the pages call the API through this server. The API refuses
// requests from an origin it doesn't know, so they are sent with its own.
export default defineConfig({
  server: {
    proxy: {
      "/api": {
        target: api,
        changeOrigin: true,
        headers: { origin: api },
      },
      "/v1": {
        target: api,
        changeOrigin: true,
        headers: { origin: api },
      },
    },
    allowedHosts: ["bore.pub"],
  },
});
