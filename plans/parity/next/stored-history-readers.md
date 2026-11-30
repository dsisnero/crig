# Next feature: preserve full-width offsets through stored history

**Status: complete (2026-11-30).** Phase 6 slice 32. Core nested history and
request readers preserve full-width source offsets. Resume from
[Anthropic native history](anthropic-native-history.md). The bounded scope below
is retained as evidence; effect envelopes are separately registered in Phase 14.
Read `plans/parity.md` first. Run all four baseline gates with
`CRYSTAL_CACHE_DIR=/private/tmp/crig-gate-cache`; tests need localhost.
Preserve unrelated `.env.enc.json` and `shard.lock`.
Pin: rig-core v0.44.0 (`2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`).

Read pinned `completion/message.rs` serde for Message, AssistantContent,
UserContent and ToolResultContent, plus `message/citation.rs` and its tests.
Direct `Crig::Completion::Text` and Source/DocumentRange already round trip
UInt64::MAX offsets. The outer legacy readers materialize JSON::Any before
reaching Text, so a nested citation above Int64::MAX cannot load. Preserve the
actual UInt64 range; floating-point conversion or narrower offsets change data.

Sweep existing stored-reader behavior with chiasmus over `completion/**/*.cr`;
read hits, ledger crystal_refs and `spec/crig/completion/citations_spec.cr`.
Current stand-ins: `completion/message/message.cr::new`,
`completion/assistant_content.cr::new`, and UserContent/ToolResultContent readers
in `completion/message.cr`. ToolResult/AssistantMessage and other enclosing
stored structures also need real nested round-trip coverage. Use typed/raw-token
dispatch once at the stored boundary, reusing Text's lenient citation loader.
Do not add a second message parser or retain compatibility readers; replace
existing dispatch and remove any superseded helper in the same slice.

Write red-first cases for full UInt64 document ranges through tagged text,
assistant/user messages, nested tool results and stored assistant turns. Keep
normal stored formats, tag failures, optional/null fields, stale citation/native
fingerprints, invalid-span drops and lenient unreadable-citation behavior green.
Keep all 14 Chat native history cells, four hard cases, nine Responses history
cells, canonical citation and indexed writer suites green. This is stored-history
parity work; provider wire JSON::Any integer limits must be tracked separately
if a concrete new provider behavior is discovered, with source/stand-in/specs.

Other native decoders, original writer sequence tests, the terminal Chat merger,
legacy RawStreamingChoice/model/WebSocket/typed request retirement and both
source adoption guards remain open in their registered phases. Do not broaden
this slice into those migrations or count their rows from synthetic attachments.
Finish all gates, no-codegen build, exact ledger updates and all three live plans;
keep parity.md under 200 lines / 16 KB and commit one atomic feature.
