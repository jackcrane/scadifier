# Scadifier API

Email and password accounts, using [Better Auth](https://better-auth.com), Drizzle
and Postgres. Requires Node 24.

## Run locally

```sh
createdb scadifier
cp .env.example .env   # then set BETTER_AUTH_SECRET
npm install
npm run dev
```

Then open http://localhost:3000 to register and log in.

## Deploy

Build the `Dockerfile` in this folder. The container applies pending migrations,
then serves on `PORT` (default 3000). Set:

| Variable             | Value                                 |
| -------------------- | ------------------------------------- |
| `DATABASE_URL`       | Postgres connection string            |
| `BETTER_AUTH_SECRET` | Output of `openssl rand -base64 32`   |
| `BETTER_AUTH_URL`    | Public URL of the API, with `https://` |

## Endpoints

| Request                        | Body                      |
| ------------------------------ | ------------------------- |
| `GET /` (web page)             |                           |
| `POST /api/auth/sign-up/email` | `name`, `email`, `password` |
| `POST /api/auth/sign-in/email` | `email`, `password`       |
| `GET /api/auth/get-session`    |                           |
| `POST /api/auth/sign-out`      |                           |
| `GET /health`                  |                           |

Bodies are JSON. Signing up or in sets a session cookie.

## Changing the schema

`src/db/schema.js` is generated from `src/auth.js`. After changing the auth
options, with `.env` loaded into your shell:

```sh
npm run auth:generate
npm run db:generate
```
