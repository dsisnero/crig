# Next feature: OpenRouter Responses target and native input adoption

**Status: completed in Phase 6 slice 23 (2026-11-29).** Historical handoff;
resume with [Copilot Responses](copilot-responses.md) and the live roadmap.
The snapshot below describes the pre-feature state. Updated 2026-11-29. Read the live roadmap, this
handoff and only the relevant Phase 6/8/11 deferrals in `plans/v44.md`.

Run the four gates with `CRYSTAL_CACHE_DIR=/private/tmp/crig-gate-cache`.
Tests require localhost sockets. Preserve unrelated `.env.enc.json` and
`shard.lock`; never stage either. Sweep semantically and read ledger refs before
adding an implementation: OpenAI and xAI already share the Responses target,
input/media encoder and body builder.

## Read and extend

The pin is rig-core v0.44.0, commit
`2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`. Upstream paths below are relative to
`vendor/rig/crates/rig-core/src`.

- `providers/openai/responses_api/wire.rs::{Responses,ReplayTarget,reads_images}`
  and `responses_api/mod.rs::{input,base,responses_request}`: OpenRouter uses
  the OpenAI Responses contract, whose model/image rule differs from the Chat
  OpenRouter policy. Verify the actual pin rather than copying its Chat rule.
- `providers/openrouter/mod.rs` and its wire/dialect source, then relevant
  `providers/openai/responses_api/wire/tests.rs` and `history_tests.rs` cells:
  verify endpoint path, system placement, file IDs and gateway behavior.
- Crystal: `src/crig/providers/openai/wire/dialects.cr` (OPENROUTER),
  `responses_api/{wire,responses_replay_target,responses_body,responses_input,responses_media}.cr`
  under `src/crig/providers/openai/`, and `wire/route/open_ai_wire.cr`.
  `Responses#replay_target` currently adopts only `openai` and `xai`.
- Public callers: `src/crig/providers/openrouter/{client,completion}.cr` and
  the existing shared client. The legacy typed OpenRouter API remains explicitly
  registered in Phase 11; retire actual Responses consumers in this slice and
  update that work item if its scope changes. Do not add a new wrapper.
- Specs: `spec/crig/providers/openai/wire/responses_{native,xai}_replay_spec.cr`,
  `responses_wire_spec.cr`, `responses_wire_decode_spec.cr`,
  `route_spec.cr` in that directory, plus OpenRouter's provider/extension/native
  Chat cases. Verify exact paths with `rg --files`.

Write the configured direct Responses descriptor and explicit routed Responses
case red first. OpenRouter defaults to Chat; select the Responses route explicitly
when testing the routed door. Extend the shared target/body/input and capture
actual unary/streaming requests, origin and per-request model overrides.
Cover native vs stale/foreign/failed turns, reasoning dependencies, custom call/
result IDs, stored continuation, wire-owned tools, system/document placement,
media downgrade, typed provider options and final raw precedence.

## Current shared-client seam

`CompletionsClient#completion_wire` lets agent/model handles honor a stored
vendor route. A plain Chat Completions client still addresses Chat. Capability
composition comes from that configured descriptor. xAI's provider wrappers,
typed request/parser stack and duplicate media factories have been deleted;
`XAI.new/from_env` use the shared client, including its native speech factory.
Do not recreate those types. Native decoder/writer integration, response-only
projection, citations, remaining typed readers and both source guards are still
open. Characterization of stored native items does not sign off the nine
remaining Responses decoder/history cells or the original 14 Chat history tests.

Finish all four gates and the no-codegen build, update inventory and all three
live plans, register any deferred behavior with source/stand-in/spec refs, and
commit one atomic feature. Copilot/Azure/Codex Responses follow as bounded slices.
