# Next feature: Azure Responses target and native input adoption

**Status: completed in Phase 6 slice 25 (2026-11-29).** Historical handoff;
resume with [Codex Responses](codex-responses.md) and the live roadmap.
The snapshot below describes the pre-feature state. Updated 2026-11-29. Read the live roadmap, this handoff
and only relevant Phase 6/8 deferrals in `plans/v44.md`.

Run the four baseline gates with `CRYSTAL_CACHE_DIR=/private/tmp/crig-gate-cache`.
Mock HTTP specs require localhost sockets, not live Azure credentials. Preserve
unrelated `.env.enc.json` and `shard.lock`. Sweep semantically and read the
ledger's refs before adding an implementation. OpenAI/xAI/OpenRouter/Copilot now
share `ResponsesReplayTarget`, `ResponsesInput`, `ResponsesMedia`, `ResponsesBody`.

## Read before changing the wire

Pin: rig-core v0.44.0, commit
`2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`, under
`vendor/rig/crates/rig-core/src`.

- `providers/openai/wire/dialects.rs::AZURE`, the configuration's `uri`/auth
  logic and `providers/openai/responses_api/wire.rs::encode_with_headers`:
  Responses passes no deployment to `provider.uri(path, None)`. Do not copy
  Chat's deployment/model/API-version URL assumption onto this route. Verify
  the exact pinned base/path behavior and current Crystal implementation.
- `responses_api/wire.rs::ReplayTarget` and `reads_images`, then
  `responses_api/mod.rs::{input,base,responses_request}`: Azure uses the OpenAI
  contract, its model vision rule and normal native identity/dependency,
  stored continuation and input-item rules. Check file-ID policy against the
  actual dialect, not a prior handoff.
- `providers/azure.rs` and related sources/tests: inspect its public config,
  explicit Responses selection and API-key versus Entra bearer authentication
  before deciding whether a public caller belongs in this slice.

Crystal:

- `src/crig/providers/openai/wire/dialects.cr::AZURE`, `openai/config.cr`,
  `openai/responses_api/{wire,responses_replay_target,responses_input,responses_body,responses_media}.cr`
  under `src/crig/providers/`, and `openai/wire/route/open_ai_wire.cr`.
  `Responses#replay_target` adopts openai/xai/openrouter/copilot only.
- `src/crig/providers/azure.cr` and its supporting files (verify with rg):
  sweep every actual Responses consumer before retaining another serializer.
- `spec/crig/providers/openai/wire/chat_azure_replay_spec.cr`,
  `responses_{native,xai,openrouter,copilot}_replay_spec.cr`,
  `responses_wire_spec.cr`, `route_spec.cr`; plus `azure_wire_model_spec.cr`,
  `azure_credential_redaction_spec.cr`, `azure_main_spec.cr`,
  `azure/{client_media,extension}_spec.cr` under `spec/crig/providers/`.

## First cases and completion

Write configured direct and explicitly routed Responses descriptor cases red
first. Capture actual unary/streaming requests, exact endpoint/auth envelope,
effective model and native origin. Cover native/stale/foreign/failed history,
reasoning/stateless dependencies, normalized call/results, stored continuation,
wire-owned tools, system/document/media policy and typed/raw final precedence.
Keep the already-native Azure Chat path, its deployment URL and both auth modes
green. Reuse the shared target/input/body and retire actual typed consumers with
source/spec evidence. Register any postponed behavior in its owning phase.

Codex Responses follows. Native decoder/writer projection, response-only
stripping, citations, typed-reader retirement and source guards remain owed.
Copilot's stored CopilotConfig/CopilotWire public API/round-trip work remains
registered in Phase 8; its native CompletionModel now drives both routes and
builds the editor envelope from the prepared request. It reads exchanged session
keys, and explicit base URLs override token routing. Do not restore its removed
independent Responses serializer/parser or OAuth-key environment aliases.

Finish all four gates and no-codegen build, inventory and all three live plans,
and one atomic commit. Stored-native characterization does not sign off the
nine remaining Responses decoder/history cells or the original 14 Chat tests.
