# Completed feature recipe: Perplexity Chat replay-target adoption

**Status: complete (2026-11-29, Phase 6 slice 14).** Retained pre-adoption
recipe/evidence. Native finalization now only joins tagged text arrays; role
merging/tool removal remain on registered typed compatibility paths. Read Phase
6 of [v44.md](../../v44.md) for landed evidence and [the live roadmap](../../parity.md)
for current counts/order. Next: [Hyperbolic Chat](hyperbolic-chat.md).

## Resume and source

Run the four gates before editing, with
`CRYSTAL_CACHE_DIR=/private/tmp/crig-gate-cache` off the repo volume. HTTP specs
need localhost sockets but no live provider credentials. Never compile
concurrently against the same cache. Preserve `.env.enc.json` and `shard.lock`.

Sweep the provider/shared-wire behavior semantically, grep endpoint/type names,
and read each relevant inventory reference before writing code. Reuse the one
target and encoder. The [completed OpenRouter recipe](openrouter-chat.md) is
historical evidence, not the current queue; do not load all completed recipes.

Upstream paths below are relative to `vendor/rig/crates/rig-core/src/`, pinned to
v0.44.0 (`2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`). Crystal paths are repo-relative.

| Read | Why |
| --- | --- |
| `providers/openai/wire/chat.rs::{rewrite_body,messages,assistant,ReplayTarget}` | Perplexity's selective text-array flattening and shared replay policy |
| `providers/openai/wire/dialects.rs::PERPLEXITY` | Exact provider identity and quirks |
| `providers/openai/wire/chat/{tests,history_tests,request_tests}.rs` | Nearest assertions; full decoder/history cells remain separate debt |
| `src/crig/providers/openai/wire/chat/chat_wire.cr` | Adopted table, no-op typed preparation, finalization and `sanitize_plain_text_history` wrapper |
| `src/crig/providers/openai/plain_text.cr` | Legacy role/tool/name transformations to compare with the pin |
| `src/crig/providers/openai/wire/chat/{replay_target,history_encoder,image_policy,quirks}.cr` | Shared native policy and encoder; verify media/tool support rather than assuming legacy behavior |
| `src/crig/providers/openai/config.cr`, `src/crig/providers/openai/wire/route/open_ai_wire.cr` | Configured direct/routed entrypoints |
| `src/crig/providers/perplexity/completion.cr` | Existing typed compatibility builder; register retirement instead of duplicating it |

## Red-first cases

1. Both configured descriptors attach the shared target and preserve the
   requested model/API/provider. Capture exact encoded requests in both unary
   and streamed routed drivers, including a model override and native history.
2. Current own native items replay; stale/foreign turns rebuild canonically and
   failed turns disappear. Preserve native fields that the pinned encoder keeps.
3. The finalizer joins only arrays whose parts are all `type: text`, with the
   pinned separator. Check mixed/raw arrays remain intact and raw precedence
   still applies; do not inherit old role merging or field stripping by accident.
4. Tool refusal/downgrade, result pairing, images and other media follow the
   actual target/dialect rules. Keep display text and omitted-media placeholders
   exact; do not infer support from an old helper's name or comment.

Keep `spec/crig/providers/openai/wire/chat_plain_text_rewrite_spec.cr`,
`chat_dialect_rewrite_spec.cr`, shared Chat replay/media/field specs,
`spec/crig/providers/perplexity_wire_model_spec.cr`, `perplexity_main_spec.cr`,
`spec/crig/providers/perplexity/extension_spec.cr` and shared
history/native/preparation suites green. Move old typed compatibility assertions
to their retained builder when the pinned wire contract differs; preserve the
assertions and register remaining source/stand-in/spec debt in the owning phase.

## Finish

Run all four gates and the no-codegen build; update inventory evidence and all
three live plans, then commit one atomic `port:` feature. Original Chat
decode-and-replay tests/adoption guards remain owed until their full assertions
pass. Keep `parity.md` below 200 lines / 16,000 bytes.

After Perplexity: Hyperbolic, then the five nontrivial typed rewrites (Groq, Mira,
llama.cpp, Moonshot, Hugging Face), Responses, native decoder/writer integration,
citations and adoption guards. Phases 7–14 still wait.
