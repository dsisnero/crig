# Completed feature recipe: Groq Chat replay-target adoption

**Status: complete (2026-11-29, Phase 6 slice 16).** Retained recipe/evidence.
Configured Groq inherits pinned defaults and uses the shared target/encoder;
raw tools append unchanged on adopted Chat wires. The explicit old rewrite and
public typed surface have registered retirement. Twelve replay cases, four
shared tool cases and one streamed-argument case pass; the original two-wire
passthrough-tools test is ported. Follow [the live roadmap](../../parity.md) for
counts/order. Next: [Mira Chat](mira-chat.md).

## Resume and source

Run all four gates before editing, with
`CRYSTAL_CACHE_DIR=/private/tmp/crig-gate-cache` off the repo volume. Never
compile concurrently against that cache. HTTP specs need localhost sockets,
not live credentials. Preserve `.env.enc.json` and `shard.lock`.

Sweep the provider/shared-wire behavior semantically, grep endpoint/type names,
and read the relevant ledger refs before writing code. Reuse the shared target
and encoder. The [completed Hyperbolic recipe](hyperbolic-chat.md) is historical
evidence, not the current queue; do not load all completed recipes.

Upstream paths below are relative to `vendor/rig/crates/rig-core/src/`, pinned to
v0.44.0 (`2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`). Crystal paths are repo-relative.

| Read | Why |
| --- | --- |
| `providers/openai/wire/dialects.rs::GROQ` and `wire.rs::Quirks::openai` | Groq inherits Chat defaults with no body-rewrite override; compare all relevant defaults with the port's explicit quirks |
| `providers/openai/wire/chat.rs::{base,messages,assistant,rewrite_body,ReplayTarget}` | Current request/tool merge and native replay contract; tree wins over older Groq issue notes |
| `providers/groq/extension.rs`, `providers/groq/extension/tests.rs` | Existing typed Groq options and reply extras |
| `providers/openai/wire/chat/{tests,history_tests,request_tests}.rs` | Nearest assertions; full native decoder/history cells remain separate debt |
| `src/crig/providers/openai/wire/chat/chat_wire.cr` | `ADOPTED_DIALECTS`, `native_history_ready?`, `prepare`, `fold_groq_native_tools` and `strip_assistant_reasoning` |
| `src/crig/providers/openai/wire/chat/{quirks,body_rewrite,replay_target,history_encoder,image_policy}.cr` | Legacy `GroqCompoundTools` policy versus native defaults and shared model/media rules |
| `src/crig/providers/openai/config.cr`, `src/crig/providers/openai/wire/route/open_ai_wire.cr` | Configured direct/routed driver entrypoints |
| `src/crig/providers/groq.cr`, `src/crig/providers/groq/extension.cr` | Existing public typed surfaces and options; register retirement instead of duplicating them |

## Decide from the pin, then write red cases

The old queue described Groq as needing its typed `prepare` moved to the native
path. Do not assume that transformation is still required: pinned `GROQ` has no
`GroqCompoundTools` rewrite override. Compare the current base/tool merge,
reasoning replay and decoder quirks first. Retire obsolete configured transforms;
port a genuinely required transform through the shared seam. Retained custom or
typed behavior needs an owning-phase work item with source/stand-in/spec refs.

1. Both configured descriptors expose the shared target with exact API/provider,
   route/auth and effective requested model. Assert encoded unary and streamed
   routed-driver requests, including model overrides and native history.
2. Current own native reasoning/details/opaque items survive as the pin specifies;
   stale/foreign turns rebuild canonically and failed turns disappear. Do not
   remove a native field solely because the legacy helper stripped it.
3. Tool calls/results use identity-keyed ids. Check typed/function/native raw
   tool shapes and final merge precedence against pinned `base`/request tests;
   do not automatically reintroduce `compound_custom` folding from old fixtures.
4. Model-specific image/media support and raw-message fields follow the shared
   target and pinned finalization. Compare single-chunk/stream decoder flags with
   the actual default; register any decoder work left to Phases 7/8 explicitly.

Keep `spec/crig/providers/openai/wire/chat_body_rewrite_spec.cr`, shared Chat
replay/media/field and history/native/preparation suites, plus
`spec/crig/providers/groq_wire_model_spec.cr`, `groq_wire_stream_spec.cr`,
`groq_main_spec.cr` and `spec/crig/providers/groq/extension_spec.cr` green.
Preserve old compatibility assertions on retained entrypoints when the native
contract differs, and register their retirement with exact references.

## Finish

Run all four gates and the no-codegen build, update inventory evidence and all
three live plans, then commit one atomic `port:` feature. Keep `parity.md` below
200 lines / 16,000 bytes. Synthetic native history does not sign off original
decoder/replay tests or source adoption guards.

After Groq: reconcile/adopt Mira, llama.cpp, Moonshot and Hugging Face, one feature
each; then Responses, native decoder/writer integration, citations and guards.
Phases 7–14 still wait.
