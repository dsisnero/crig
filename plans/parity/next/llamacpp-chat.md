# Completed feature recipe: llama.cpp native Chat and vendor API

**Status: complete (2026-11-29, Phase 6 slice 18).** Retained recipe/evidence.
Native replay, final merged tool-choice refusal and pinned buffered defaults
landed. The old wrapper/parser/dummy key were removed; LlamaCpp.new/from_env
return the shared client. Native HTTP checks cover listing, root verification,
embedding and rerank; raw timings use the existing extension. Sixteen replay
cases pass. Follow [the live roadmap](../../parity.md) for counts/order.
Next: [Moonshot Chat](moonshot-chat.md).

## Resume

Run all four gates first with `CRYSTAL_CACHE_DIR=/private/tmp/crig-gate-cache`
off the external volume. Never compile concurrently against that cache. Mock
HTTP specs need localhost sockets, not live credentials. Preserve unrelated
`.env.enc.json` and `shard.lock`. Sweep behavior with chiasmus, grep endpoints/types
and read the ledger refs before implementing; reuse existing shared paths.

**User direction:** match the pinned vendor API directly. Remove old interfaces
and migrate callers/tests in the same feature; do not preserve compatibility.
Historical compatibility-retention instructions are debt to retire, not policy.
Mira is the current example: its vendor constructors return the shared configured
OpenAI client instead of a parallel provider stack.

## Source and current files

Paths below are relative to vendor/rig/crates/rig-core/src, pinned to v0.44.0
(2d1071e0e0c602f994e9d6cfd8cf5faea6f53650); Crystal paths are repo-relative.

| Read | Why |
| --- | --- |
| `providers/openai/wire/dialects.rs::LLAMACPP` | Optional bearer auth, root management routes, tools/results, rerank and endpoint policy |
| `providers/openai/wire/chat.rs::{base,rewrite_body,ReplayTarget}` | LlamaCpp finalizer rejects a forced function, inspecting the final merged tool_choice; native replay and shared model/media policy |
| `providers/llamacpp/mod.rs` and its children | Exact public constructors/configuration, extensions and management operations; avoid carrying obsolete v0.43 types forward |
| `providers/openai/wire/chat/{tests,request_tests,history_tests}.rs` | Exact tool-choice and replay assertions; original native decoder/history work stays separate |
| `src/crig/providers/openai/wire/chat/chat_wire.cr` | Adopted table/readiness guard, old LlamaCpp typed preparation and finalization |
| `src/crig/providers/openai/wire/chat/{replay_target,history_encoder,quirks,body_rewrite,image_policy}.cr` | Shared policies and existing decoder flag; compare the actual pin before retaining single-chunk behavior |
| `src/crig/providers/llamacpp.cr` and `src/crig/providers/llamacpp/` | Current public/management surfaces and callers to replace or directly align |
| `src/crig/providers/openai/{config,completions_client}.cr`, `src/crig/providers/mira.cr` | Shared configured client and vendor constructor pattern; Mira has no compatibility wrapper |

## Red-first slice

1. Both configured descriptors expose the shared replay target, correct API/provider,
   effective requested model and route/auth. Check empty/nonempty optional keys.
2. Own native fields/reasoning/opaque parts survive, stale/foreign turns rebuild,
   failures disappear and tool identities pair exactly. Use shared media policy.
3. Forced function choices, typed or raw merged, fail exactly as the pin does;
   auto/none/required and native raw-tool merging remain correct. Do not move a
   typed-only refusal past a raw override without checking pinned merge timing.
4. Capture actual routed unary/stream requests with a model override and native
   history. Compare buffered/single-chunk defaults and preserve real management,
   listing, verification and rerank behavior while migrating the public API.

Keep shared replay/media/field, native/history/preparation, Chat body/stream tests,
all llama.cpp provider/extension/management specs and examples green. Remove old
provider parsers/builders if the pinned module is now shared-client constructors;
update consumers and ledger evidence directly. Register genuinely separate
remaining work with source/standing file/spec refs in its owning phase.

## Finish

Run all four gates plus the no-codegen build; update inventory and all three live
plans and commit one atomic feature. Keep parity.md under 200 lines / 16,000 bytes.
Do not sign off native decoder/history/adoption guards with synthetic inputs.
After llama.cpp: Moonshot and Hugging Face, then Responses, native writer/decoder,
citations and guards. Phases 7–14 still wait.
