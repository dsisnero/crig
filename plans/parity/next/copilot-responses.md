# Next feature: Copilot Responses target and native input adoption

**Status: completed in Phase 6 slice 24 (2026-11-29).** Historical handoff;
resume with [Azure Responses](azure-responses.md) and the live roadmap.
The snapshot below describes the pre-feature state. Updated 2026-11-29. Read the live roadmap, this handoff and only
relevant Phase 6/8 deferrals in `plans/v44.md`.

Run all four baseline gates with `CRYSTAL_CACHE_DIR=/private/tmp/crig-gate-cache`;
mock HTTP tests require localhost sockets, not live credentials. Preserve
unrelated `.env.enc.json` and `shard.lock`. Sweep semantically and read ledger
refs before adding any implementation. OpenAI, xAI and OpenRouter already share
`ResponsesReplayTarget`, `ResponsesInput`, `ResponsesMedia` and `ResponsesBody`.

## Source and seams

Pinned rig-core v0.44.0, commit
`2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`, under
`vendor/rig/crates/rig-core/src`:

- `providers/copilot/wire.rs`: the actual configuration/wrapper API,
  model-route hook (any case-insensitive `codex` substring), credential-resolved
  host, completion envelope, panel/edits intent and the dialect's Responses
  defaults. Preserve session-token semantics; tests must not perform live OAuth.
- `providers/openai/responses_api/wire.rs::{ReplayTarget,reads_images}` and
  `responses_api/mod.rs::{input,base,responses_request}`: use its OpenAI
  contract, provider/model identity, call-ID and reasoning dependency rules.
  Verify Copilot's file-ID/media policy against the pinned dialect; do not
  infer it from the current Chat quirks.
- `providers/openai/responses_api/wire/tests.rs::each_dialect_encodes_what_its_endpoint_reads`
  and nearby Copilot/provider-option tests; `providers/copilot`'s own tests.
  Original native decoder/history cells remain a separate prerequisite.

Crystal:

- `src/crig/providers/copilot.cr`, `copilot/oauth.cr`, `copilot/models.cr` and
  `copilot/extension.cr`; the configured model/wrapper already drives the
  route-dispatching wire. Read its actual callers before replacing a type.
- `src/crig/providers/openai/wire/dialects.cr::COPILOT{,_HOOKS}` and
  `wire/route/open_ai_wire.cr`; `Responses#replay_target` currently adopts
  `openai`, `xai`, `openrouter`. Extend the existing target/input/body.
- `spec/crig/providers/copilot_wire_model_spec.cr`,
  `copilot_headers_spec.cr`, `copilot_credential_redaction_spec.cr`,
  `copilot_response_spec.cr`, `copilot/{auth,extension,non_chat_wires}_spec.cr`;
  shared `openai/wire/responses_{native,xai,openrouter}_replay_spec.cr` and
  `route_spec.cr` supply the transport-capture pattern.

## First cases and finish

Write the configured direct Responses target and Codex-routed descriptor cases
red first. Capture actual unary/streaming payloads on both doors, including
native history and effective model overrides. Capture the Copilot public wrapper
with panel/edits intent too: its custom headers must reach the same native body
without running the default envelope twice. Cover strict tools by default
(request/raw/wire definitions), system messages in input, file-ID downgrade,
normalized call/result pairing, stored continuation, stateless ciphertext,
typed/raw precedence, response provenance and credential redaction.

Keep the default Chat route for non-Codex models and its native replay tests
green. Migrate real legacy consumers with their owning API, rather than adding a
compatibility wrapper. Register any postponed API behavior with source,
stand-in and green specs in the owning phase.

Azure/Codex Responses follow. Native writer/decoder projection, response-only
stripping, citations, typed-reader retirement and both source guards remain owed;
no stored-native characterization signs off the nine remaining Responses history
cells or the original 14 Chat history tests. Finish the four gates, no-codegen
build, inventory/live-plan updates and one atomic feature commit.
