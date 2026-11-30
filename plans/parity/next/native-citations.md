# Next feature: canonical citations and indexed writer projection

**Status: complete (2026-11-30).** Phase 6 slice 30. Canonical types,
writer backfill and Responses projection are committed together. Resume from
[Chat native decoder adoption](chat-native-decoder.md). The text below is the
completed slice's bounded scope, retained as evidence.
Read `plans/parity.md` first. Run the four baseline gates using
`CRYSTAL_CACHE_DIR=/private/tmp/crig-gate-cache`; HTTP specs need localhost, not
live credentials. Preserve unrelated `.env.enc.json` and `shard.lock`.

Pin: rig-core v0.44.0 (`2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`).
Read `vendor/rig/crates/rig-core/src/completion/message/citation.rs` (Citation,
Source, SourceLocation, ranges, attach and tests), `wire/citation.rs` (WireCitation
and range resolution), and `operation/completion.rs::{cite_item,cite,set_citations}`.
Then read Responses `streaming.rs::{citations_of,source_of,done}` and exact
`streaming/tests.rs::{every_annotation_type_cites_the_whole_block_on_both_routes,a_restated_message_is_cited_once}`.
Responses offsets have no documented unit: the pin cites the whole text block,
leaving offsets in native annotations. Do not invent a character/byte mapping.

Sweep behavior with chiasmus scoped to core completion/wire/operation files and
OpenAI provider files; read hits and ledger refs before adding canonical types.
No normalized citation model is implemented in the current core. Current
stand-ins are exact raw annotations held by `responses_api/decoder.cr::done_text`
and `responses_native.cr`, plus legacy provider-specific metadata. Reuse the
indexed writer in `operation/turn/indexed.cr`, `operation/indexed_draft.cr` and
`wire/out/indexed.cr`: add close-time resolution and edits to queued/consumed ends,
replacement versus appended sources and exact deduplication/order rules. Split
new types/specs into per-type files; do not grow the old message/stream monoliths.

Both native decoder modes now share one raw state machine. Do not restore typed
chunks, Codex envelope repair, issuer gates or sidecar metadata. Native item bytes
and annotations remain as stated; canonical citation projection is additional
public information and must not mutate the native replay item. Port source/range
and exact Responses citation tests red first; verify unary/streamed parity,
restatement without duplicates, malformed/unknown annotations and backfill before
and after end consumption. Existing raw-annotation tests must stay green:
`spec/crig/providers/openai/responses_streaming_citations_spec.cr`,
`wire/responses_wire_decode_spec.cr` and `responses_api/streaming_restatement_spec.cr`.
Keep all nine `responses_api/native_history_spec.cr` and four
`native_streaming_spec.cr` tests, seven named/custom Responses replay suites,
public ChatGPT/Copilot/Azure captures, writer and agent-fold suites green.

No original writer sequence, Chat history or global adoption guard is signed off
by the Responses work alone. The legacy RawStreamingChoice adapter cannot carry
native text/reasoning/opaque ends; its P7 retirement and P8 public typed/model/
WebSocket migration are registered in `plans/v44.md` with concrete consumers.
Do not add compatibility branches to preserve those interfaces in this slice.

Finish four gates, no-codegen build, inventory and all three live plan updates;
keep the entrypoint under 200 lines / 16 KB. Commit one atomic feature before the
next decoder/citation consumer. Claim exact rows only when their full assertions
pass; keep any bounded follow-up registered with source, stand-in and green specs.
