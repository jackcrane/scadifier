// What was sent to and received from the model, as log events kept apart from the
// spans: AGENT_TRACE_CONTENT is `full` (default), `manifest` or `off`. Pictures
// are never included, only their ids.
import { createHash } from "node:crypto";
import { emitLog } from "./otel.js";

export const mode = () => process.env.AGENT_TRACE_CONTENT || "full";

const maxString = 32 * 1024;
const maxEvent = 256 * 1024;
export const sha256 = (text) => createHash("sha256").update(text).digest("hex");

const secrets = /\b(Bearer\s+[A-Za-z0-9._~+/=-]{8,}|sk-[A-Za-z0-9_-]{8,})/g;

/** Safe to export: secrets removed, pictures named instead of copied, long text cut. */
export function scrub(input) {
  if (typeof input === "string") {
    const text = input.replace(secrets, "[redacted]").replace(/data:image\/[^"\s]+/g, "[image]");
    return text.length <= maxString ? text : `${text.slice(0, maxString)}…[truncated ${text.length - maxString} bytes]`;
  }
  if (Array.isArray(input)) return input.map(scrub);
  if (!input || typeof input !== "object") return input;
  // Files are named, never copied: a PDF's pages are content of their own.
  if (input.type === "image" || input.type === "document") {
    return { type: `${input.type}_ref`, image_id: input.source?.image_id };
  }
  return Object.fromEntries(
    Object.entries(input)
      .filter(([key]) => key !== "signature" && key !== "cache_control")
      .map(([key, v]) => [key, scrub(v)]),
  );
}

/** One entry for each message sent: its shape, size and hash, not its words. */
export function manifest(messages) {
  return messages.map((message, seq) => {
    const blocks = Array.isArray(message.content) ? message.content : [{ type: "text", text: message.content }];
    const text = JSON.stringify(message);
    const images = JSON.stringify(blocks).split('"type":"image"').length - 1;
    return {
      seq,
      role: message.role,
      block_types: blocks.map((block) => block.type),
      bytes: Buffer.byteLength(text),
      sha256: sha256(text).slice(0, 16),
      image_count: images,
    };
  });
}

/** The messages the model has not been sent before: those after its last turn. */
export function delta(messages) {
  const last = messages.findLastIndex((message) => message.role === "assistant");
  return messages.slice(last + 1);
}

export function event(name, data, span, more = {}) {
  if (mode() !== "full") return;
  let body = JSON.stringify(scrub(data));
  if (body.length > maxEvent) body = `${body.slice(0, maxEvent)}…[truncated ${body.length - maxEvent} bytes]`;
  emitLog(body, { "event.name": name, ...more }, { span });
}

const registered = new Set();

/** Logs a prompt or the tools once for each distinct version. Returns its hash. */
export function register(name, content, span, more = {}) {
  if (content === undefined) return undefined;
  const hash = sha256(JSON.stringify(content));
  if (!registered.has(name + hash)) {
    registered.add(name + hash);
    event(name, content, span, { ...more, "scadifier.content.sha256": hash });
  }
  return hash;
}
