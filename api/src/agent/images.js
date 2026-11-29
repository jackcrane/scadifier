import { and, eq, inArray } from "drizzle-orm";
import { db } from "../db/index.js";
import { image } from "../db/agent-schema.js";

/** Calls `visit` for every block, including those inside tool results. */
export function eachBlock(messages, visit) {
  for (const message of messages) {
    if (!Array.isArray(message.content)) continue;
    for (const block of message.content) {
      visit(block);
      if (block?.type === "tool_result" && Array.isArray(block.content)) block.content.forEach(visit);
    }
  }
}

export const isReference = (block) => block?.type === "image" && block.source?.type === "scadifier_image";

/**
 * Replaces references to stored images with their bytes, in place. Returns the ids
 * of any that are not this user's, in this thread.
 */
export async function resolveImages(messages, userId, threadId) {
  const blocks = [];
  eachBlock(messages, (block) => isReference(block) && blocks.push(block));
  if (!blocks.length) return [];
  const ids = [...new Set(blocks.map((block) => String(block.source.image_id)))];
  const rows = threadId
    ? await db
        .select({ id: image.id, mime: image.mime, data: image.data })
        .from(image)
        .where(and(eq(image.userId, userId), eq(image.threadId, threadId), inArray(image.id, ids)))
    : [];
  const found = new Map(rows.map((row) => [row.id, row]));
  const missing = ids.filter((id) => !found.has(id));
  if (missing.length) return missing;
  for (const block of blocks) {
    const row = found.get(block.source.image_id);
    block.source = { type: "base64", media_type: row.mime, data: row.data.toString("base64") };
  }
  return [];
}
