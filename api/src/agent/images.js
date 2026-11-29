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

/** A picture or a PDF kept in the thread, named rather than sent inline. */
export const isReference = (block) =>
  (block?.type === "image" || block?.type === "document") && block.source?.type === "scadifier_image";

/**
 * Replaces references to stored files with their bytes, in place. Returns the ids of
 * any that are not this user's, in this thread, or not the kind the block says.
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
  const wrongKind = (block) =>
    (block.type === "document") !== (found.get(block.source.image_id)?.mime === "application/pdf");
  const missing = [...new Set(blocks.filter(wrongKind).map((block) => String(block.source.image_id)))];
  missing.push(...ids.filter((id) => !found.has(id) && !missing.includes(id)));
  if (missing.length) return missing;
  for (const block of blocks) {
    const row = found.get(block.source.image_id);
    block.source = { type: "base64", media_type: row.mime, data: row.data.toString("base64") };
  }
  return [];
}
