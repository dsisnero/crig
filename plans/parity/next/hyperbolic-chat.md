# Completed feature recipe: Hyperbolic Chat replay-target adoption

**Status: complete (2026-11-29, Phase 6 slice 15).** Retained pre-adoption
recipe/evidence. The configured dialect now inherits the pinned no-op rewrite;
its explicit old rewrite tag remains registered compatibility. Read Phase 6 of
[v44.md](../../v44.md) for landed evidence and [the live roadmap](../../parity.md)
for current counts/order. Next: [Groq Chat](groq-chat.md).

## Resume and source

Run all four gates with `CRYSTAL_CACHE_DIR=/private/tmp/crig-gate-cache` before
editing. Keep the cache off the repo volume; never compile concurrently against
it. HTTP specs need localhost sockets, not live credentials. Preserve
`.env.enc.json` and `shard.lock`.

Do the scoped semantic sweep, endpoint/type-name grep and inventory-reference
reads required by `AGENTS.md`. Reuse the shared target/encoder. The
[completed Perplexity recipe](perplexity-chat.md) is historical evidence; do not
load completed recipes as part of the normal resume path.

Upstream paths below are relative to `vendor/rig/crates/rig-core/src/`, pinned to
v0.44.0 (`2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`). Crystal paths are repo-relative.

| Read | Why |
| --- | --- |
| `providers/openai/wire/dialects.rs::HYPERBOLIC` | Native Chat inherits `Quirks::openai()`'s no-op body rewrite; read its explicit capability and route overrides |
| `providers/openai/wire/chat.rs::{rewrite_body,messages,assistant,ReplayTarget}` | Shared native shape and policy; do not infer behavior from the port's legacy `Hyperbolic` enum variant |
| `providers/openai/wire/chat/{tests,history_tests,request_tests}.rs` | Nearest assertions; full native decoder/history cells remain separate debt |
| `src/crig/providers/openai/wire/chat/chat_wire.cr` | Adopted table, no-op typed preparation and legacy Hyperbolic finalizer branch |
| `src/crig/providers/openai/plain_text.cr` | Old tool/field/empty-turn sanitization to retire or keep explicitly on compatibility paths |
| `src/crig/providers/openai/wire/chat/{replay_target,history_encoder,image_policy,quirks,body_rewrite}.cr` | Shared policy/media encoding and the local legacy variant |
| `src/crig/providers/openai/config.cr`, `src/crig/providers/openai/wire/route/open_ai_wire.cr` | Actual configured direct/routed driver entrypoints |
| `src/crig/providers/hyperbolic.cr` | Existing public typed completion surface; register retirement rather than duplicating it |

## Red-first characterization

1. Both configured descriptors attach the shared target and keep the expected
   API/provider/requested model and route. Capture exact encoded requests through
   unary and streamed routed drivers, including a model override and native turn.
2. Own native fields/parts survive; stale/foreign turns rebuild canonically and
   failed turns are omitted. Raw message fields, empty turns and role placement
   must not be stripped or merged by the old sanitizer on the native path.
3. Tools follow the shared unsupported-tool adaptation, with exact call/result
   display text; finalization must not delete that history or silently advertise
   unsupported tools.
4. Images and other media follow the pinned target/model policy. Check content
   arrays and image hints remain intact where supported, and exact placeholders
   appear where not. Do not introduce a second encoder or a redundant no-op body
   builder; use the existing finalization seam.

Keep `spec/crig/providers/openai/wire/chat_plain_text_rewrite_spec.cr`, shared
Chat replay/media/field and history/native/preparation suites,
`spec/crig/providers/hyperbolic_wire_model_spec.cr`, `hyperbolic_main_spec.cr`
and `spec/crig/providers/hyperbolic/client_media_spec.cr` green. Preserve old
typed compatibility assertions on their retained builder, with upstream source,
stand-in and spec references registered in the owning phase. Retire the local
legacy rewrite variant only when all its consumers can migrate.

## Finish and hand off

Run all four gates and the no-codegen build, update inventory evidence and all
three live plans, then commit one atomic `port:` feature. Keep `parity.md` below
200 lines / 16,000 bytes. Synthetic native replay does not sign off original
decode-and-replay tests or the source adoption guards.

After Hyperbolic: carry the five nontrivial typed rewrites (Groq, Mira, llama.cpp,
Moonshot, Hugging Face) onto the native path, one feature at a time; then
Responses, native decoder/writer integration, citations and guards. Phases 7–14 wait.
