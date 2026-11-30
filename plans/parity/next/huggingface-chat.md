# Completed feature recipe: Hugging Face native Chat and vendor API

**Status: complete (2026-11-29, Phase 6 slice 20).** Retained pre-adoption recipe.
All named Chat adopters now have their target/encoder. Hugging Face qualification
runs before native history/base construction; raw model precedence is unchanged.
Shared constructors/media factories replace its old wrappers/builders/aliases.
Sixteen replay cases and migrated native HTTP/media/agent/env cases pass. The
old model-name tool guard no longer affects native Chat; its typed API retirement
remains Phase 8 debt. Deleted wrapper paths below are historical, not resume inputs.
Follow [the live roadmap](../../parity.md) for counts/order.
Next: [OpenAI Responses](openai-responses.md).

## Resume

Run all four gates first with `CRYSTAL_CACHE_DIR=/private/tmp/crig-gate-cache`
off the external volume; never compile concurrently against it. Mock HTTP specs
need localhost sockets, not credentials. Preserve unrelated `.env.enc.json` and
`shard.lock`. Sweep behavior semantically, grep endpoint/type names and read the
ledger refs before writing code. Reuse the shared target/encoder and native
client. Follow only relevant links, not every completed recipe.

**User direction:** match the pinned vendor API directly, remove old interfaces
and migrate callers/tests. No compatibility shims. The constructors in Mira,
LlamaCpp and Moonshot illustrate the shared-client pattern.

## Source and current files

Upstream paths below are relative to vendor/rig/crates/rig-core/src, pinned to
v0.44.0 (2d1071e0e0c602f994e9d6cfd8cf5faea6f53650). Crystal paths are repo-relative.

| Read | Why |
| --- | --- |
| `providers/huggingface.rs` | Exact new/from_env, model constants, image-generation names and HFInference-only media requirement |
| `providers/openai/wire/dialects.rs::HUGGINGFACE` | Default backend/routing, credentials, endpoint paths and native policy |
| `providers/openai/wire/chat.rs::{base,encode_with_headers,ReplayTarget}` | Qualify the effective requested model before base encoding; final HuggingFaceRouter rewrite is a no-op |
| `providers/openai/wire.rs::SubRoute`, `wire/route.rs` and related tests | Router backend URI and Fireworks model identifiers; qualification must be idempotent |
| `providers/openai/wire/chat/{request_tests,history_tests,tests}.rs` | Exact nearest assertions; original native writer/history cells remain separate |
| `src/crig/providers/openai/wire/chat/chat_wire.cr` | Last unadopted configured Chat branch: typed qualify_huggingface_model and native readiness/adopted table |
| `src/crig/providers/openai/wire/chat/{history_encoder,replay_target,image_policy,quirks,body_rewrite}.cr` | Shared native/model/media policy; avoid a second encoder |
| `src/crig/providers/huggingface.cr`, `huggingface/{client,completion,client_media,image_generation}.cr` | Old public wrappers/typed parser and media consumers to migrate |
| `src/crig/providers/openai/{config,completions_client}.cr` and native media wires | Shared configured client; expose the required native media doors there rather than retaining provider wrappers |

## Red-first slice

1. Configured direct/routed descriptors expose the shared target, exact API/
   provider/model, route/auth and backend. Test default and explicit sub-routes.
2. Current native reasoning/opaque items survive; stale/foreign turns rebuild
   and failed turns disappear. Check whole/composite paired ids, raw tools,
   media policy and supported image hints without losing metadata.
3. Compare Fireworks qualification and raw-model precedence to pinned assembly
   order. Cover per-request overrides, already-qualified models and both actual
   routed unary/stream requests, reusing the shared base construction.
4. Match vendor constructors/constants and migrate HTTP/error/agent/example
   callers. Preserve/gate transcription and image generation on HFInference;
   inspect native config/media wires before adding methods or porting old helpers.

Update `spec/crig/providers/openai/wire/chat_replay_spec.cr`'s adoption guard
from the current negative Hugging Face assertion to a positive target assertion.
Keep `spec/crig/providers/huggingface_main_spec.cr`, `huggingface_wire_model_spec.cr`,
`spec/crig/providers/huggingface/client_media_spec.cr`, shared Chat routing/body/
replay/media/history/native/preparation suites and relevant modality specs green.
Register genuinely separate remaining work with upstream, standing-file and spec
refs in its owning phase. Historical retention instructions are migration debt.

## Finish

Run all four gates plus the no-codegen build, update inventory and all three live
plans, and commit one atomic feature. Keep parity.md under 200 lines / 16,000 bytes.
After this last configured Chat adopter: Responses, native writer/decoder
integration, citations and source guards. Do not retire shared typed conversion
until its remaining real consumers migrate, and do not sign off original native
history/decoder cells with synthetic inputs. Phases 7–14 still wait.
