# Audit (Phase 0)

What the repository had when the assistant was added (2026-11-29).

1. **Rendering.** The bundled OpenSCAD 2026.11.27 (Manifold) runs as a subprocess
   with the program on standard input. Geometry is exported as OFF, which keeps
   `color()`, parsed by `OFFParser` and drawn with Metal by `SceneRenderer`, which
   can already draw off screen.
2. **Buffer.** One document in an `NSTextView`. `EditorController.version` counts
   changes. Programmatic edits through `shouldChangeText`/`didChangeText` join undo.
3. **Project.** There is none: no files on disk, no `include` directory, no assets.
4. **Auth.** Better Auth. The app keeps a 90-day session token and a 15-minute JWT
   in the Keychain. The agent endpoints verify the JWT.
5. **API.** Node 24, Hono, Drizzle and Postgres in `api/`. No rate limiting or
   metering existed. Secrets come from the environment.
6. **Deployment target.** macOS 15: `@Observable` and Swift 6 concurrency.
7. **Anthropic docs** (read 2026-11-29): `anthropic-version: 2026-10-21`; thinking is
   `thinking: {type: adaptive}` with `output_config.effort`; Opus 5.5 cannot turn it
   off, Sonnet 5.5 uses `between_tools`; fine-grained tool streaming is
   `eager_input_streaming` on each tool; `temperature` is rejected.
