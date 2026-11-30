# Completed feature recipe: Moonshot native Chat and vendor API

**Status: complete (2026-11-29, Phase 6 slice 19).** Retained recipe/evidence.
Native Chat and post-merge tool-choice policy landed on both regions. Vendor
constructors return shared clients for both formats; old wrappers/builders and
URL-fallback helpers are removed, with callers migrated. The shared Anthropic
connection preserves its dialect; unsigned native thinking is separately owed
in Phase 10 and its overstated ledger claim is corrected. Sixteen replay cases
pass. Follow [the live roadmap](../../parity.md) for counts/order.
Next: [Hugging Face Chat](huggingface-chat.md).

## Resume

Run all four gates first with `CRYSTAL_CACHE_DIR=/private/tmp/crig-gate-cache`
off the external volume. Never compile concurrently against that cache. Mock
HTTP specs need localhost sockets, not live credentials. Preserve unrelated
`.env.enc.json` and `shard.lock`. Sweep behavior semantically, grep endpoint/type
names and read every relevant ledger ref before writing code.

**User direction:** follow the pinned vendor API directly. Remove old provider
interfaces/parser stacks, migrate callers/tests and avoid compatibility shims.
The completed Mira/llama.cpp recipes are historical evidence; read only relevant
links. Reuse the target/encoder and configured client seams.

## Source and current files

Upstream paths are relative to vendor/rig/crates/rig-core/src, pinned to v0.44.0
(2d1071e0e0c602f994e9d6cfd8cf5faea6f53650). Crystal paths are repo-relative.

| Read | Why |
| --- | --- |
| `providers/moonshot.rs`, `providers/moonshot/tests.rs` | Exact constants/image rule and new/from_env plus anthropic_new/anthropic_from_env; no old provider-specific builders |
| `providers/openai/wire/dialects.rs::{MOONSHOT,MOONSHOT_CHINA}` | Shared provider name, regional URLs, MOONSHOT_API_BASE override, schema refusal, inherited buffered default |
| `providers/anthropic/wire.rs` and dialect definitions | Actual Moonshot Messages format/region/auth/envelope behavior; do not infer it from the old URL normalizer |
| `providers/openai/wire/chat.rs::{base,rewrite_body,ReplayTarget}` | Inspect final merged tool_choice: forced function refuses, required becomes auto and adds the exact user steering turn |
| `providers/openai/wire/chat/{tests,request_tests,history_tests}.rs` | Exact tests; synthetic replay does not close original native decoder/history debt |
| `src/crig/providers/openai/wire/chat/chat_wire.cr` | Adopted table/readiness guard, old Moonshot typed preparation and refusal/steering helpers |
| `src/crig/providers/openai/wire/chat/{history_encoder,replay_target,image_policy,quirks,body_rewrite}.cr` | Existing identity, media and reasoning policy; compare actual decoder defaults |
| `src/crig/providers/moonshot.cr`, `src/crig/providers/moonshot/{reads_images,extension}.cr` | Public wrappers/URL normalization to align or remove; keep canonical model rules and typed extensions |
| `src/crig/providers/openai/{config,completions_client}.cr`, shared Anthropic config/client files | Reuse configured native clients; add required native door on the shared seam instead of a new provider wrapper |

## Red-first slice

1. Direct/routed descriptors on both regions use the shared target and exact
   API/provider/effective requested model, auth and route. Capture actual unary
   and streamed requests with model overrides and own native history.
2. Current native reasoning/details/opaque items survive; stale/foreign turns
   rebuild and failed turns disappear. Check long/composite paired call ids,
   catalog/unlisted image rules, supported media and raw message precedence.
3. Forced tool choices from typed or raw final bodies refuse, including shapes
   without type tags. Raw auto overrides a typed forced value. Required steering
   reads the final merged value and appends the exact pinned user message once;
   do not keep the old typed-only preparer beside native finalization.
4. Match vendor public constructors/constant names and both formats directly.
   Migrate native HTTP/error/agent/example callers; preserve regions and env
   configuration. Do not add aliases for removed legacy interfaces.

Keep `spec/crig/providers/moonshot_spec.cr`, `moonshot_wire_model_spec.cr`,
`spec/crig/providers/moonshot/{reads_images,extension}_spec.cr`, shared Chat
body/history/media/field/native/preparation suites and relevant Anthropic route
specs green. Option read-through (including thinking.keep) remains registered
in its owning phase unless the actual mapped behavior is implemented here.

## Finish

Run all four gates plus the no-codegen build, update inventory and all three
live plans, and commit one atomic feature. Keep parity.md under 200 lines /
16,000 bytes. Native writer/decoder/history/citation/adoption guards remain owed
until their real assertions pass. After Moonshot: Hugging Face, then Responses,
native writer/decoder integration, citations and guards. Phases 7–14 still wait.
