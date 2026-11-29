# Deviations from the specification

## Not built yet

- **Telemetry (§17 except the ledger).** No OpenTelemetry traces, metrics or content
  capture, no relay, no dev stack, dashboards or alerts, and no `trace_id`.
  `scadifier_usage` has no `trace_id`. This leaves M1's acceptance unmet.
- **Evals (§14)**, render golden tests and a network-policy unit test. A `make lint`
  check forbids the provider's host and key pattern in the app instead.
- **Accuracy extensions (§13)**: verifier, parameter sweep, example canon.
- **Compaction (§4.5).** A thread that passes 70% of the context window stops and
  asks for a new one. `kind: summary` is accepted but never written.
- `count_tokens` passthrough, `GET /v1/usage`, "Ask about this view", per-run
  limit settings other than cost, default model in Settings, copy-id menu items.
- Account deletion cascades in the database, but the app has no way to delete an
  account.

## Done differently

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
