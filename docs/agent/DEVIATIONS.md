# Deviations from the specification

## Not built yet

- **Telemetry (§17), the rest of it.** No per-account content opt-out, no
  `capture_full_request`, no dev stack, dashboards or alerts, and `trace_id` is not
  stored in the ledger or threads. The app sends traces only; tool, compile and gate
  metrics are counted by the relay from those.
- **Evals (§14)**, render golden tests and a network-policy unit test. A `make lint`
  check forbids the provider's host and key pattern in the app instead.
- **Accuracy extensions (§13)**: verifier, parameter sweep, example canon.
- **Compaction (§4.5).** A thread that passes 70% of the context window stops and
  asks for a new one. `kind: summary` is accepted but never written.
- `count_tokens` passthrough, `GET /v1/usage`, per-run
  limit settings other than cost, default model in Settings, copy-id menu items.
- Account deletion cascades in the database, but the app has no way to delete an
  account.

## Done differently

- **PDF attachments (asked for since).** Up to 8 MB each, kept in the thread's image
  store and sent as `document` blocks. They are sent again with every turn.
- **Markup (asked for since).** The viewer's pen draws on a held view. What is drawn
  goes with the next message as a picture and the model coordinates under it, and the
  `request_markup` tool lets the model ask for it. It stands in for "Ask about this
  view". Strokes are discarded when the pen is turned off or the model changes.
- **Telemetry reports cost in dollars** (`scadifier.cost.usd`,
  `scadifier.agent.run.cost`), not micro-dollars. The ledger and the app's usage
  event keep whole micro-dollars. `scadifier.tool.requests` counts each tool the
  model asked for, from its answers; `scadifier.tool.calls` counts those run.
- **The server's default model is Haiku.** The app remembers the last one picked.
- **History rows** show no snippet or model badge; the snippet is the row's tooltip.
- **OTLP is hand-written, in the JSON encoding**, not `http/protobuf`: no new
  dependency, and the TracePlus receiver takes JSON. `OTEL_EXPORTER_OTLP_PROTOCOL`
  is ignored. `OTEL_TRACES_SAMPLER` too: everything is sent. Telemetry is off unless
  `OTEL_EXPORTER_OTLP_ENDPOINT` is set. The semantic-convention names follow the
  specification's text; no version is pinned.
- **Old renders are not trimmed (§4.5).** Thinking blocks are bound to the history
  before them, so editing it is refused. The proxy also asks for `drop_block`, for
  when an app update changes the prompt of a conversation under way. Server-side
  context editing would be the way to trim.
- **Thinking is always Standard**; the setting was removed on request.
- **Asked for since (2026-11-29).** The editor's selection is always sent, with no
  "Include selection" chip. There is no first-run notice or settings text about where
  data goes (§12); consent is assumed. The empty state is blank: no
  heading or example prompts. Models are named without version or capability hint.
- **Placement.** The panel is the sidebar's AI tab, as asked, not an inspector.
  History is one popover, not a popover and a full view. No swipe actions. ⌘N is left
  to File ▸ New Window.
- **No Swift package.** The code is in `Core/Agent` and `Features/Agent` of the app
  target, which is folder-synced.
- **One-file project.** There is only the open document, called `main.scad`. Other
  paths are refused, and checkpoints are copies of the text.
- **Local cache** is one JSON file per thread; the "outbox" is the messages that have
  no sequence number yet. Offline renames and deletes are not queued.
- **Images** are stored in Postgres (`bytea`): there was no object storage. Encryption
  at rest is whatever the database host provides. The image id is `img_<sha256>`.
  `GET /threads/:id/images/:id` was added for other devices.
- **Search** is Postgres `ILIKE` on titles and unindexed full text on messages, with
  no highlighted snippet.
- **Models.** Haiku 5.5 does support thinking. Each model carries `thinking_levels`,
  the request fields for Off, Standard and Deep.
- **Sections** are cut by OpenSCAD (a `difference` with a colored cutter), so the cap
  is exact.
- **Overlays** are drawn with Core Graphics over the viewer's own render. Markers
  have leader lines and no 3D spheres. `iso` is azimuth −55° from +X.
- **Tools run one at a time**, including read-only ones.
- **Process limits.** A 60-second timeout, then SIGKILL. No memory ceiling or process
  group.
- **Reference** (`lookup_reference`) is a short first-party list of built-ins, so there
  is no CC-BY-SA text to attribute. No libraries are discovered.
- A run that changes files and stops without `finish_task` is reminded once, then
  marked unverified.
- Rate limiting is in memory, per server process.
