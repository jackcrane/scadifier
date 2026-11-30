import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import { createServer } from "node:http";
import { after, before, describe, it } from "node:test";
import { baseURL, startTestServer } from "./server.js";

let server;
let billingAccount;
let upstream;
/** What the stand-in for Anthropic was last asked, and what it answers. */
const provider = { requests: [], status: 200 };
/** What a stand-in collector was sent. */
const exported = [];
let collector;

const events = [
  ["message_start", { message: { usage: { input_tokens: 1000, cache_read_input_tokens: 10_000, output_tokens: 1 } } }],
  ["content_block_start", { index: 0, content_block: { type: "text", text: "" } }],
  ["content_block_delta", { index: 0, delta: { type: "text_delta", text: "Hi" } }],
  ["content_block_stop", { index: 0 }],
  ["content_block_start", { index: 1, content_block: { type: "tool_use", id: "t", name: "read_file", input: {} } }],
  ["content_block_stop", { index: 1 }],
  ["message_delta", { delta: { stop_reason: "end_turn" }, usage: { output_tokens: 500 } }],
  ["message_stop", {}],
]
  .map(([type, data]) => `event: ${type}\ndata: ${JSON.stringify({ type, ...data })}\n\n`)
  .join("");

before(async () => {
  upstream = createServer((request, response) => {
    let body = "";
    request.on("data", (chunk) => (body += chunk));
    request.on("end", () => {
      provider.requests.push({ headers: request.headers, body: JSON.parse(body) });
      if (provider.status !== 200) {
        response.writeHead(provider.status, { "content-type": "application/json" });
        return response.end(JSON.stringify({ type: "error", error: { type: "overloaded_error" } }));
      }
      response.writeHead(200, { "content-type": "text/event-stream", "request-id": "req_1" });
      response.end(events);
    });
  });
  await new Promise((resolve) => upstream.listen(0, resolve));
  collector = createServer((request, response) => {
    let body = "";
    request.on("data", (chunk) => (body += chunk));
    request.on("end", () => {
      exported.push({ path: request.url, body });
      response.end("{}");
    });
  });
  await new Promise((resolve) => collector.listen(0, resolve));
  process.env.OTEL_EXPORTER_OTLP_ENDPOINT = `http://127.0.0.1:${collector.address().port}`;
  process.env.ANTHROPIC_BASE_URL = `http://127.0.0.1:${upstream.address().port}`;
  process.env.ANTHROPIC_API_KEY = "test-key";
  server = await startTestServer();
  ({ billingAccount } = await import("../src/db/billing-schema.js"));
});
after(async () => {
  await server?.stop();
  upstream?.close();
  collector?.close();
});

let accounts = 0;
async function user() {
  const headers = { Origin: baseURL, "Content-Type": "application/json" };
  const signUp = await server.app.request(`${baseURL}/api/auth/sign-up/email`, {
    method: "POST",
    headers,
    body: JSON.stringify({ name: "A", email: `agent${++accounts}@example.com`, password: "correct horse" }),
  });
  const { token, user: account } = await signUp.json();
  // Subscribed, so the agent takes their calls.
  await server.db.insert(billingAccount).values({
    userId: account.id,
    status: "active",
    priceMicroUSD: 5_000_000,
    periodStart: new Date(Date.now() - 60_000),
    periodEnd: new Date(Date.now() + 30 * 24 * 60 * 60 * 1000),
  });
  const access = await server.app.request(`${baseURL}/api/auth/token`, {
    headers: { Authorization: `Bearer ${token}` },
  });
  return (await access.json()).token;
}

function call(token, method, path, body, headers = {}) {
  const raw = Buffer.isBuffer(body);
  return server.app.request(`${baseURL}/v1/agent${path}`, {
    method,
    headers: {
      ...(token && { Authorization: `Bearer ${token}` }),
      ...(body && !raw && { "Content-Type": "application/json" }),
      ...headers,
    },
    body: raw ? body : body && JSON.stringify(body),
  });
}

async function newThread(token) {
  const id = randomUUID();
  assert.equal((await call(token, "POST", "/threads", { id, model: "claude-sonnet-5-5" })).status, 201);
  return id;
}

const request = {
  model: "claude-sonnet-5-5",
  max_tokens: 100_000,
  stream: true,
  messages: [{ role: "user", content: "hello" }],
};
const message = (id, text = "hi", role = "user") => ({ client_msg_id: id, role, content: [{ type: "text", text }] });

describe("agent authorization", () => {
  it("needs an access token", async () => {
    assert.equal((await call(null, "GET", "/models")).status, 401);
    assert.equal((await call("made-up", "GET", "/models")).status, 401);
  });

  it("lists models with vision", async () => {
    const body = await (await call(await user(), "GET", "/models")).json();
    assert.equal(body.default, "claude-haiku-5-5");
    assert.ok(body.models.every((model) => model.vision));
  });

  it("answers 404 for another user's thread on every route", async () => {
    const [owner, other] = [await user(), await user()];
    const id = await newThread(owner);
    const run = await (await call(owner, "POST", `/threads/${id}/runs`, { device_id: "a" })).json();
    const attempts = [
      ["GET", `/threads/${id}`],
      ["PATCH", `/threads/${id}`, { title: "mine" }],
      ["DELETE", `/threads/${id}`],
      ["POST", `/threads/${id}/messages`, { expected_last_seq: 0, messages: [message("m")] }],
      ["POST", `/threads/${id}/images`, Buffer.from("png"), { "Content-Type": "image/png" }],
      ["GET", `/threads/${id}/images/img_x`],
      ["POST", `/threads/${id}/runs`, { device_id: "b" }],
      ["POST", `/runs/${run.run_id}/heartbeat`, {}],
      ["POST", `/runs/${run.run_id}/end`, { outcome: "finished" }],
      ["POST", "/threads", { id, model: "claude-sonnet-5-5" }],
    ];
    for (const [method, path, body, headers] of attempts) {
      assert.equal((await call(other, method, path, body, headers)).status, 404, `${method} ${path}`);
    }
    assert.equal((await (await call(other, "GET", "/threads")).json()).threads.length, 0);
  });
});

describe("threads", () => {
  it("appends once however often a batch is sent", async () => {
    const token = await user();
    const id = await newThread(token);
    const batch = { expected_last_seq: 0, messages: [message("a"), message("b")] };
    for (let attempt = 0; attempt < 2; attempt++) {
      const body = await (await call(token, "POST", `/threads/${id}/messages`, batch)).json();
      assert.deepEqual(body.messages.map((m) => m.seq), [1, 2]);
    }
    const stale = await call(token, "POST", `/threads/${id}/messages`, {
      expected_last_seq: 0,
      messages: [message("c")],
    });
    assert.equal(stale.status, 409);
    assert.equal((await stale.json()).error.messages.length, 2);
  });

  it("lets one device run a thread at a time, and records a waiting question", async () => {
    const token = await user();
    const id = await newThread(token);
    const run = await (await call(token, "POST", `/threads/${id}/runs`, { device_id: "a" })).json();
    assert.equal((await call(token, "POST", `/threads/${id}/runs`, { device_id: "b" })).status, 409);
    await call(token, "POST", `/runs/${run.run_id}/end`, { outcome: "awaiting_user", pending_tool_use_id: "t" });
    const { thread } = await (await call(token, "GET", `/threads/${id}`)).json();
    assert.equal(thread.run_state, "awaiting_user");
    assert.equal(thread.pending_tool_use_id, "t");
    assert.equal((await call(token, "POST", `/threads/${id}/runs`, { device_id: "b" })).status, 201);
  });

  it("searches, archives and deletes", async () => {
    const token = await user();
    const id = await newThread(token);
    await call(token, "POST", `/threads/${id}/messages`, {
      expected_last_seq: 0,
      messages: [message("a", "a headphone hook")],
    });
    const found = async (query) => (await (await call(token, "GET", `/threads?${query}`)).json()).threads.length;
    assert.equal(await found("q=headphone"), 1);
    assert.equal(await found("q=gearbox"), 0);
    await call(token, "PATCH", `/threads/${id}`, { archived: true });
    assert.equal(await found(""), 0);
    assert.equal(await found("state=archived"), 1);
    assert.equal((await call(token, "DELETE", `/threads/${id}`)).status, 204);
    assert.equal((await call(token, "GET", `/threads/${id}`)).status, 404);
  });
});

describe("messages proxy", () => {
  it("refuses models off the list, unknown fields and server tools", async () => {
    const token = await user();
    for (const change of [
      { model: "claude-2" },
      { temperature: 1 },
      { stream: false },
      { tools: [{ type: "web_search_20250305", name: "web_search" }] },
    ]) {
      assert.equal((await call(token, "POST", "/messages", { ...request, ...change })).status, 400);
    }
  });

  it("passes the stream through, adds the key, caps tokens and records the cost", async () => {
    const token = await user();
    const id = await newThread(token);
    const response = await call(token, "POST", "/messages", request, { "X-Agent-Thread-Id": id });
    const text = await response.text();
    assert.ok(text.startsWith(events));
    const figures = JSON.parse(text.split("event: scadifier_usage\ndata: ")[1]);
    // 1000 in at $2, 10,000 read at $0.10 and 500 out at $10, per million, is 8000.
    // The user is shown it with the 40% margin: 8000 / 0.6.
    assert.equal(figures.cost_micro_usd, 13333);
    const sent = provider.requests.at(-1);
    assert.equal(sent.headers["x-api-key"], "test-key");
    assert.equal(sent.body.max_tokens, 32000);
    assert.match(sent.body.metadata.user_id, /^[0-9a-f]{64}$/);
    const { thread } = await (await call(token, "GET", `/threads/${id}`)).json();
    assert.equal(thread.usage_totals.cost_micro_usd, 13333);
  });

  it("asks for thinking that no longer fits to be dropped", async () => {
    const token = await user();
    await (await call(token, "POST", "/messages", { ...request, thinking: { type: "adaptive" } })).text();
    const sent = provider.requests.at(-1);
    assert.equal(sent.body.thinking.block_binding.prefix_mismatch_behavior, "drop_block");
    assert.equal(sent.headers["anthropic-beta"], "thinking-binding-controls-2026-08-01");
  });

  it("resolves only this thread's images", async () => {
    const token = await user();
    const id = await newThread(token);
    const upload = await call(token, "POST", `/threads/${id}/images`, Buffer.from("png"), {
      "Content-Type": "image/png",
    });
    const { image_id } = await upload.json();
    const body = {
      ...request,
      messages: [{ role: "user", content: [{ type: "image", source: { type: "scadifier_image", image_id } }] }],
    };
    const elsewhere = await newThread(token);
    assert.equal((await call(token, "POST", "/messages", body, { "X-Agent-Thread-Id": elsewhere })).status, 400);
    assert.equal((await call(token, "POST", "/messages", body, { "X-Agent-Thread-Id": id })).status, 200);
    assert.equal(provider.requests.at(-1).body.messages[0].content[0].source.type, "base64");
  });

  it("sends an attached PDF as a document, and only as one", async () => {
    const token = await user();
    const id = await newThread(token);
    const upload = await call(token, "POST", `/threads/${id}/images?source=user_attachment`, Buffer.from("%PDF-1.7"), {
      "Content-Type": "application/pdf",
    });
    const { image_id } = await upload.json();
    const send = (type) =>
      call(
        token,
        "POST",
        "/messages",
        {
          ...request,
          messages: [{ role: "user", content: [{ type, source: { type: "scadifier_image", image_id } }] }],
        },
        { "X-Agent-Thread-Id": id },
      );
    assert.equal((await send("image")).status, 400);
    assert.equal((await send("document")).status, 200);
    const [sent] = provider.requests.at(-1).body.messages[0].content;
    assert.equal(sent.source.media_type, "application/pdf");
    const fake = await call(token, "POST", `/threads/${id}/images`, Buffer.from("hello"), {
      "Content-Type": "application/pdf",
    });
    assert.equal(fake.status, 400);
  });

  it("passes upstream errors through, and answers its own for the quota and kill switch", async () => {
    const token = await user();
    provider.status = 529;
    assert.equal((await call(token, "POST", "/messages", request)).status, 529);
    provider.status = 200;

    await server.db.update(billingAccount).set({ status: "canceled" });
    const over = await call(token, "POST", "/messages", request);
    assert.equal(over.status, 429);
    assert.equal((await over.json()).error.type, "quota_exceeded");
    await server.db.update(billingAccount).set({ status: "active" });

    process.env.AGENT_DISABLED = "true";
    assert.equal((await call(token, "POST", "/messages", request)).status, 503);
    delete process.env.AGENT_DISABLED;
  });
});

describe("telemetry", () => {
  const all = (path) => exported.filter((e) => e.path === path).map((e) => e.body).join("");

  it("exports traces, logs and metrics, with no secrets or pictures", async () => {
    const { flush } = await import("../src/telemetry/otel.js");
    const token = await user();
    const traceparent = `00-${"a".repeat(32)}-${"b".repeat(16)}-01`;
    const body = { ...request, messages: [{ role: "user", content: "key sk-ant-abcdefghij1234" }] };
    const response = await call(token, "POST", "/messages", body, { traceparent });
    await response.text();
    assert.equal(response.headers.get("x-trace-id"), "a".repeat(32));
    await flush(true);
    assert.match(all("/v1/traces"), /chat claude-sonnet-5-5/);
    assert.ok(all("/v1/traces").includes("a".repeat(32)));
    assert.match(all("/v1/logs"), /gen_ai.output.messages/);
    // The answer, put back together from its pieces.
    assert.ok(all("/v1/logs").includes('\\"text\\":\\"Hi\\"'));
    const metrics = exported
      .filter((e) => e.path === "/v1/metrics")
      .flatMap((e) => JSON.parse(e.body).resourceMetrics[0].scopeMetrics[0].metrics);
    const latest = (name) => metrics.findLast((metric) => metric.name === name);
    // Dollars, not micro-dollars: one call here costs less than a cent.
    const cost = latest("scadifier.cost.usd");
    assert.equal(cost.unit, "USD");
    assert.ok(cost.sum.dataPoints.every((point) => point.asDouble > 0 && point.asDouble < 1));
    const requests = latest("scadifier.tool.requests").sum.dataPoints;
    assert.ok(requests.some((point) => point.attributes.some((a) => a.value.stringValue === "read_file")));
    for (const { body: sent } of exported) {
      assert.doesNotMatch(sent, /sk-ant-abc|test-key|Bearer |data:image/);
    }
  });

  it("relays the app's spans, deciding who sent them and dropping the rest", async () => {
    const span = {
      traceId: "c".repeat(32),
      spanId: "d".repeat(16),
      name: "execute_tool edit_file",
      startTimeUnixNano: "1000000000",
      endTimeUnixNano: "2000000000",
      attributes: [
        { key: "gen_ai.tool.name", value: { stringValue: "edit_file" } },
        { key: "scadifier.user.id", value: { stringValue: "forged" } },
        { key: "source_code", value: { stringValue: "cube(1);" } },
      ],
    };
    const send = (token) =>
      server.app.request(`${baseURL}/v1/telemetry/otlp/v1/traces`, {
        method: "POST",
        headers: { "Content-Type": "application/json", ...(token && { Authorization: `Bearer ${token}` }) },
        body: JSON.stringify({ resourceSpans: [{ scopeSpans: [{ spans: [span] }] }] }),
      });
    assert.equal((await send()).status, 401);
    exported.length = 0;
    assert.equal((await send(await user())).status, 200);
    const sent = all("/v1/traces");
    assert.match(sent, /execute_tool edit_file/);
    assert.match(sent, /scadifier-app/);
    assert.doesNotMatch(sent, /forged|source_code|cube\(1\)/);
  });
});
