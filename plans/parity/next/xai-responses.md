# Next feature: xAI Responses target and native input adoption

**Status: completed in Phase 6 slice 22 (2026-11-29).** Historical handoff;
resume with [OpenRouter Responses](openrouter-responses.md) and the live roadmap.
The snapshot below describes the pre-feature state. Updated 2026-11-29. Read the live roadmap first, then this handoff
and only the relevant Phase 6 deferrals in `plans/v44.md`.

## Start here

Run the four gates with `CRYSTAL_CACHE_DIR=/private/tmp/crig-gate-cache`.
Mock HTTP tests require localhost sockets. Preserve unrelated `.env.enc.json`
and `shard.lock`. Do the scoped semantic sweep and read ledger refs before
writing another target/encoder: the Responses substrate now exists.

OpenAI's configured direct and routed Responses descriptors use
`ResponsesReplayTarget`, `ResponsesInput`, `ResponsesMedia` and `ResponsesBody`
under `src/crig/providers/openai/responses_api/`. Extend these shared types for
xAI rather than creating a parallel implementation. `Responses#replay_target`
currently adopts only the `openai` dialect. The other dialects still use the
private `typed_responses_request` and `ResponsesRequestBuilder`; retire each
branch with its adopter. Generic/custom typed APIs and WebSocket adoption remain
registered in Phases 6/8.

## Read and port

The pin is rig-core v0.44.0, commit
`2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`, under
`vendor/rig/crates/rig-core/src`.

- `providers/openai/responses_api/wire.rs::{ReplayTarget,reads_images}`:
  xAI catalog/fallback vision rule, no assistant image/audio/video, dialect file
  IDs and xAI's extra image-file-ID refusal; same identity, dependency,
  continuation and normalized-call rules as OpenAI.
- `providers/openai/responses_api/mod.rs::{input,base,responses_request}`:
  reuse the native input/body and merged options. xAI keeps system messages in
  input, uses `/v1/responses`, and cannot compose native output with tools.
- `providers/openai/responses_api/wire/tests.rs`:
  `the_xai_dialect_keeps_every_system_message_in_input` and its nearby media/
  contract cells; inspect exact assertions before marking a ledger row ported.
- Crystal: `providers/xai.cr`, `providers/openai/wire/dialects.cr`,
  `providers/openai/responses_api/{wire,responses_replay_target,responses_media,responses_body,responses_input}.cr`
  under `src/crig/`; verify paths with `rg --files`.
- Specs: `spec/crig/providers/xai/{api,client}_spec.cr`,
  `spec/crig/providers/openai/wire/responses_wire_spec.cr` and
  `responses_wire_decode_spec.cr`; reuse the native OpenAI replay suite's
  direct/routed driver transport pattern.

Write the configured xAI descriptor case red first. Then capture actual direct
and routed unary/streamed input, native vs foreign/failed turns, per-request model
policy, file-ID refusal/downgrade, system placement, tool pairing, stored results
and raw precedence. Keep shared history/native/preparation/agent-fold suites green.

## Still owed

Native decoder/writer integration, response-only stripping during native
projection, citations and both adoption guards remain open. Stored native
characterization does not sign off the decoder-dependent Responses history
cells or the original 14 Chat history tests. Other Responses dialects
(OpenRouter/Copilot/Azure/Codex) follow as bounded adopters. Options mapping and
body-policy checks remain Phase 8 work; their existing refusal stays explicit.

Finish the four gates and no-codegen build, inventory evidence, all three live
plans and one atomic `port:` commit before starting another feature.
