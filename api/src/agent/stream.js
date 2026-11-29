// Reads the Messages API's event stream on its way past, for the ledger.

export function usageReader() {
  const decoder = new TextDecoder();
  let buffer = "";
  const result = { usage: {}, complete: false, error: false, firstTokenAt: null };

  function read(event) {
    const data = event
      .split("\n")
      .filter((line) => line.startsWith("data:"))
      .map((line) => line.slice(5).trimStart())
      .join("\n");
    if (!data) return;
    let value;
    try {
      value = JSON.parse(data);
    } catch {
      return;
    }
    if (value.type === "message_start") Object.assign(result.usage, value.message?.usage);
    // Later counts are cumulative, so they replace earlier ones.
    if (value.type === "message_delta") {
      for (const [key, count] of Object.entries(value.usage || {})) {
        if (count !== null) result.usage[key] = count;
      }
    }
    if (value.type === "content_block_delta") result.firstTokenAt ??= Date.now();
    if (value.type === "message_stop") result.complete = true;
    if (value.type === "error") result.error = true;
  }

  return {
    result,
    push(chunk) {
      buffer += decoder.decode(chunk, { stream: true }).replaceAll("\r", "");
      let end;
      while ((end = buffer.indexOf("\n\n")) >= 0) {
        read(buffer.slice(0, end));
        buffer = buffer.slice(end + 2);
      }
    },
    /** Whether the last chunk stopped partway through an event. */
    get isMidEvent() {
      return buffer.length > 0;
    },
  };
}
