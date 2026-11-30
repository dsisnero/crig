# Next feature: Chat native decoder adoption and original history cells

**Status: complete (2026-11-30).** Phase 6 slice 31. The native decoder,
all 14 original history cells and four hard cases landed together. Resume from
[stored-history readers](stored-history-readers.md). The scope below is retained
as evidence.
Read `plans/parity.md` first. Run the four baseline gates with
`CRYSTAL_CACHE_DIR=/private/tmp/crig-gate-cache`; HTTP specs need localhost.
Preserve unrelated `.env.enc.json` and `shard.lock`.
Pin: rig-core v0.44.0 (`2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`).

Read `vendor/rig/crates/rig-core/src/providers/openai/wire/chat.rs` from
`ChatDecoder` onward, plus `chat/history_tests.rs` (all 14 cells), decoder tests
and the dialect quirks it actually reads. Sweep the behavior with chiasmus scoped
to `src/crig/providers/openai/wire/chat/**/*.cr`, internal Chat compatibility
files and `operation/**/*.cr`, then read hits and every ledger crystal_ref.

The existing decoder is `src/crig/providers/openai/wire/chat/stream_decoder.cr`,
with `frame.cr`, `event.cr`, `reasoning_detail.cr` and the existing Chat wire
consumer. It writes the old slot API and typed sidecar metadata. Replace the
behavior in place with the pin's raw/native indexed protocol. Reuse
`operation/turn/indexed.cr`, `operation/turn/indexed_citations.cr`, indexed Out
and the shared history targets/encoders already adopted by the named dialects;
do not add parallel parsers, provider allowlists or compatibility branches.
Keep the native Responses decoder and all citation/replay assertions green.

Port the original history tests red first, including native eligibility only
for completed items, response-only field removal, custom-call shape and edits,
model/dialect reasoning fields and details, Mistral thinking, Perplexity text
exchanges, malformed/typeless parts, audio transcript projection, placeholders
and indexless calls. Preserve provider-specific observable behavior from the pin;
never weaken an assertion because a legacy decoder used a different shape.
Existing Chat stream/unary/request/provider specs must pass using the migrated
native behavior. Check all decoder consumers before removing a typed helper.

The legacy RawStreamingChoice adapter still loses native text/reasoning/opaque
ends. Its retirement with actual public model consumers is registered in P7/P8;
this slice must use the configured core driver to verify real native replay and
must not introduce metadata shims. Retire actual conflicting consumers in this
slice or register bounded follow-up work with upstream source, current stand-in
and specs in the owning phase. Original writer sequence tests, other providers
and both global adoption guards remain open until their full contracts pass.
The separate P6 stored-history boundary follow-up (registered by slice 30) must
replace outer JSON::Any readers before full UInt64 document offsets can round
trip inside Message; direct Text/Source storage already covers UInt64::MAX.
Do not silently narrow those source offsets during decoder adoption.

Finish all four gates and no-codegen build, update exact inventory rows and all
three live plans, and write the next bounded handoff. Keep parity.md under
200 lines / 16 KB. Commit one completed feature atomically before starting another.
