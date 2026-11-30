# Scadifier API

Email, password and passkey accounts, using [Better Auth](https://better-auth.com), Drizzle
and Postgres. Requires Node 24.

## Run locally

```sh
createdb scadifier
cp .env.example .env   # then set BETTER_AUTH_SECRET
npm install
npm run dev
```

The pages come from the web app in `app/`. Build it first, then open
http://localhost:3000/login:

```sh
npm --prefix ../app install
npm --prefix ../app run build
```

While working on the pages, `npm start` in `app/` reloads them as you edit and
passes `/api` and `/v1` on to this server.

## Test

```sh
npm test
```

Needs the web app built, and a running Postgres, where it creates a throwaway database and drops it
afterward. It uses `postgres://localhost:5432/postgres` unless
`TEST_DATABASE_URL` says otherwise, and never reads `.env`.

## Deploy

Build the `Dockerfile` in this folder from the repository root, so it can build
`app/` too: `docker build -f api/Dockerfile .`. The container applies pending migrations,
then serves on `PORT` (default 3000). Set:

| Variable             | Value                                 |
| -------------------- | ------------------------------------- |
| `DATABASE_URL`       | Postgres connection string            |
| `BETTER_AUTH_SECRET` | Output of `openssl rand -base64 32`   |
| `BETTER_AUTH_URL`    | Public URL of the API, with `https://` |

## Endpoints

| Request                        | Body                      |
| ------------------------------ | ------------------------- |
| `GET /`, `/login`, `/register`, `/account` (web pages) |                           |
| `POST /api/auth/sign-up/email` | `name`, `email`, `password` |
| `POST /api/auth/sign-in/email` | `email`, `password`       |
| `GET /api/auth/get-session`    |                           |
| `POST /api/auth/sign-out`      |                           |
| `POST /api/auth/update-user`   | `name`                    |
| `POST /api/auth/change-email`  | `newEmail`                |
| `POST /api/auth/change-password` | `currentPassword`, `newPassword` |
| `GET /api/auth/token`          |                           |
| `GET /api/auth/one-time-token/generate` |                  |
| `POST /api/auth/one-time-token/verify` | `token`           |
| `GET /api/auth/passkey/generate-register-options` |        |
| `POST /api/auth/passkey/verify-registration` | `response` |
| `GET /api/auth/passkey/generate-authenticate-options` |    |
| `POST /api/auth/passkey/verify-authentication` | `response` |
| `GET /health`                  |                           |

Bodies are JSON. Signing up or in sets a session cookie and returns the session
`token`.

### Tokens

The Mac app keeps two tokens:

- **Refresh token:** the session token. It lasts 90 days, is extended by use, and
  stops working at sign-out. Send it as `Authorization: Bearer <token>`.
- **Access token:** a JWT from `GET /api/auth/token`, lasting 15 minutes. Verify
  it with the keys at `GET /api/auth/jwks`.

## Agent

Under `/v1/agent`, authorized by the access token. Set `ANTHROPIC_API_KEY`;
`.env.example` lists the optional limits and the kill switch.

| Request                                  | Purpose                              |
| ---------------------------------------- | ------------------------------------ |
| `GET /models`                            | Models a user may choose             |
| `POST /messages`                         | Streaming passthrough to Anthropic   |
| `GET /usage`                             | This billing cycle, and top-ups      |
| `POST`, `GET /threads`                   | Create, list and search              |
| `GET`, `PATCH`, `DELETE /threads/:id`    | Read, rename, archive, pin, delete   |
| `POST /threads/:id/messages`             | Append                               |
| `POST /threads/:id/images`, `GET …/:img` | Pictures and PDFs messages refer to  |
| `POST /threads/:id/runs`                 | Claim a thread                       |
| `POST /runs/:id/heartbeat`, `…/end`      | Keep or release the claim            |

Every call to the model is written to the `ai_usage` table with an estimated cost
from `src/agent/pricing.js`. Logs never hold message content. The rate limit is
kept in memory, so it counts per process.

## Payments

Stripe sells the subscription and top-ups; see
[STRIPE_INTEGRATION_TODO.md](../STRIPE_INTEGRATION_TODO.md). Without `STRIPE_SK`
the server runs, and nobody can subscribe.

| Request                          | Purpose                                  |
| -------------------------------- | ---------------------------------------- |
| `GET /v1/billing`                | Subscription, usage, balance, saved card |
| `POST /v1/billing/checkout`      | A Checkout page for the subscription     |
| `POST /v1/billing/checkout/confirm` | Sync on return from Checkout          |
| `POST /v1/billing/portal`        | Stripe's billing portal                  |
| `POST /v1/billing/sync`          | Re-read the subscription from Stripe     |
| `POST /v1/billing/topups`        | Charge the saved card for more usage     |
| `POST /api/stripe/webhook`       | Signed events from Stripe                |

Costs sent to the app have the margin in them; the database holds what the
provider charges.

## Telemetry

Metrics, spans and model logs carry `gen_ai.request.model`, to break them down by
model. Set `OTEL_EXPORTER_OTLP_ENDPOINT` to send traces, logs and metrics as OTLP over
HTTP, JSON-encoded. The app's spans arrive through
`POST /v1/telemetry/otlp/v1/traces` and are passed on. Logs include what the model
was sent and answered unless `AGENT_TRACE_CONTENT` is `manifest` or `off`.

## Changing the schema

`src/db/schema.js` is generated from `src/auth.js`; the agent's tables are
written by hand in `src/db/agent-schema.js`. After changing the auth
options, with `.env` loaded into your shell:

```sh
npm run auth:generate
npm run db:generate
```
