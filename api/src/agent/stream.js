// Reads the Messages API's event stream on its way past, for the ledger.

export function usageReader() {
  const decoder = new TextDecoder();
  let buffer = "";
  const result = {
    usage: {},
    complete: false,
    error: false,
    firstTokenAt: null,
    id: null,
    model: null,
    stopReason: null,
    content: [],
    dropped: 0,
  };
  const note = (list) => (result.dropped += (list || []).filter((t) => t.type === "thinking_dropped").length);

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
    if (value.type === "message_start") {
      Object.assign(result.usage, value.message?.usage);
      result.id = value.message?.id;
      result.model = value.message?.model;
      note(value.message?.input_transformations);
    }
    if (value.type === "content_block_start") result.content[value.index] = { ...value.content_block };
    const block = result.content[value.index];
    if (value.type === "content_block_delta" && block) {
      const { delta = {} } = value;
      if (delta.type === "text_delta") block.text = (block.text || "") + delta.text;
      if (delta.type === "thinking_delta") block.thinking = (block.thinking || "") + delta.thinking;
      if (delta.type === "input_json_delta") block.partial = (block.partial || "") + delta.partial_json;
    }
    if (value.type === "content_block_stop" && block?.partial !== undefined) {
      try {
        block.input = JSON.parse(block.partial || "{}");
        delete block.partial;
      } catch {
        // Cut off: kept as the text that arrived.
      }
    }
    // Later counts are cumulative, so they replace earlier ones.
    if (value.type === "message_delta") {
      result.stopReason = value.delta?.stop_reason ?? result.stopReason;
      note(value.input_transformations);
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
