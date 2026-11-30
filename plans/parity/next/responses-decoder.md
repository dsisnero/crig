# Next feature: Responses native decoder and indexed completion writer

**Status: complete — Phase 6 slices 28–29, 2026-11-30.**
The indexed writer and both raw Responses decoder modes landed; nine original
history cells and four exact argument-stream cells pass. Next:
[canonical citations and writer projection](native-citations.md).
Original scope follows for reference; indexed citations and legacy public stream
adapter/typed WebSocket retirement remain registered in Phases 6–8.
Read `plans/parity.md` first and run four baseline gates. Cache stays at
`/private/tmp/crig-gate-cache`; HTTP specs need localhost, not live keys.
Preserve unrelated `.env.enc.json` and `shard.lock`.

Pin: rig-core v0.44.0 (`2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`).
Read `vendor/rig/crates/rig-core/src/operation/completion.rs` (indexed writer,
closing complete/incomplete, native lifecycle, publish/merge/order),
`providers/openai/responses_api/streaming.rs::{ResponsesDecoder,Decoder}` and
`responses_api/history_tests.rs`. The writer's completed provider item becomes
the block's native; an unfinished item keeps no native. Preserve tool-call facts
announced and streamed, missing-index behavior, terminal ciphertext ownership,
terminal-only hosted items, shifted terminal ordering and reasoning dependencies.

Sweep existing behavior before writing types with chiasmus scoped to
`src/crig/operation/**/*.cr` and `src/crig/providers/openai/**/*.cr`; then read
hits and all ledger refs. Existing `operation/completion.cr` has native merge and
preparation. `operation/turn/indexed.cr`, `operation/{block,indexed_draft}.cr`
and `wire/out/indexed.cr` now implement the public indexed writer; reuse them.
`operation/turn.cr` still owns the legacy slot/draft consumers queued for retirement.
`providers/openai/responses_api/decoder.cr` emits typed positional metadata;
`streaming.cr`, classifier/event/frame/document files and `wire/out.cr` are its
actual seams. Replace those consumers in place; split new types/specs into their
own files rather than appending to monoliths. Check all other decoder consumers
before changing the shared writer. Its new public protocol has 15 characterization
cells in `spec/crig/operation/indexed_writer_spec.cr`; keep them green. The 17
declaration rows and three exact stream-start cells are ported, while the
original writer sequence tests remain owed. Transcript validation now accepts
sparse/out-of-order starts and requires tool names exactly on call starts.
Keep the nine missing Responses history cells
as the end-to-end contract: port them red first and replay real decoded unary and
streamed replies through configured wires. The ledger identifies the exact tests.
Do not substitute manually attached native values for decoder assertions.

Every configured Responses dialect already has the shared replay target/body/
input; the provider allowlist and private typed fallback are gone. Keep all seven
native replay suites, wire/route/storage, decoder classification/restatement,
ChatGPT/Copilot/Azure/xAI public model and shared fold/agent cases green. Native
response-only field stripping and citations must follow the pin; if a bounded
slice must defer a behavior, register its source, stand-in and green specs in the
owning phase, not only in a source comment. Fourteen original Chat history cells
and both source adoption guards remain open. Public typed Responses/WebSocket
retirement is registered in Phase 8; options mapping/check_body are also P8 work.

Finish four gates, no-codegen build, inventory and all three live plan updates.
Keep the entrypoint below 200 lines / 16 KB and commit one atomic feature before
moving to citations or the next decoder slice. Use the actual scope to decide
which original rows are complete; do not drain rows for partial assertions.
