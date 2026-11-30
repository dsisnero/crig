# Next feature: Codex Responses target and native input adoption

**Status: complete — Phase 6 slice 26, 2026-11-30.**
Implemented by `responses_codex_replay_spec.cr` and the shared target/body.
The live next feature is [custom Responses fallback retirement](custom-responses.md).
Original scope follows for reference. Read the live roadmap, this handoff and only
relevant Phase 6/8 deferrals in `plans/v44.md`.

Run the four baseline gates with `CRYSTAL_CACHE_DIR=/private/tmp/crig-gate-cache`.
Mock HTTP tests need localhost sockets, not live ChatGPT credentials or OAuth.
Preserve unrelated `.env.enc.json` and `shard.lock`. Sweep semantically and read
ledger refs before writing a second encoder: OpenAI/xAI/OpenRouter/Copilot/Azure
already share `ResponsesReplayTarget`, `ResponsesInput`, `ResponsesMedia`,
`ResponsesBody` and target-aware preparation.

## Pin and source

rig-core v0.44.0, commit `2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`, under
`vendor/rig/crates/rig-core/src`:

- `providers/chatgpt/mod.rs::DIALECT` and its actual configuration, identity,
  account headers, session correlator, instruction placement and file-ID policy.
  This is the `chatgpt` provider / `ResponsesContract::Codex`, distinct from
  Copilot's Codex-named models on the OpenAI Responses contract.
- `providers/openai/responses_api/wire.rs::{Responses,ReplayTarget,reads_images}`:
  Codex always asks for SSE even in unary mode, accepts a relaxed content type,
  uses OpenAI vision fallback, and normal native identity/dependency policies.
- `responses_api/mod.rs::{input,base,responses_request,include_ciphertext}`:
  stateless reasoning regardless of a caller's store setting; skip unresolved
  reasoning and rebuild its following item without identity; base omits the
  temperature/token-cap/schema fields the contract does not accept. Match
  post-merge forced `store:false` and unconditional ciphertext inclusion.
- `completion/options/merge.rs::Rewrite::{CodexStore,ReasoningCiphertext}` and
  `providers/openai/options.rs::check_body`: inspect exact raw precedence and
  refusal semantics before claiming fields are stripped or accepted. Existing
  Phase 8 option/body checks remain registered work; do not silently ignore a
  contract requirement or preserve the old typed behavior by accident.
- Responses wire/history tests, ChatGPT provider tests and relevant cassettes:
  use the actual pin, not pre-v44 stateless assumptions.

## Existing Crystal seams

- `src/crig/providers/openai/wire/dialects.cr::CHATGPT`,
  `openai/responses_api/{wire,responses_replay_target,responses_body,responses_input,responses_media}.cr`
  under `src/crig/providers/`. `Responses#replay_target` currently adopts only
  openai/xai/openrouter/copilot/azure.openai. The private typed fallback remains
  for Codex and custom dialects. Replace the actual Codex consumer in place.
- `src/crig/providers/chatgpt.cr`: its public model already drives the shared
  Responses wire. Preserve account/identity headers and test the actual driver
  requests, not only a detached policy object. Inspect any remaining public
  typed or WebSocket consumers before deleting a helper.
- `spec/crig/providers/chatgpt_dialect_spec.cr`, `chatgpt_streamed_reply_spec.cr`, `chatgpt_credential_redaction_spec.cr`,
  `openai/wire/{responses_wire,responses_wire_decode,route}_spec.cr` and the
  `responses_{native,xai,openrouter,copilot,azure}_replay_spec.cr` suites.
  Verify further exact paths with `rg --files`.

Write configured direct and routed target cases red first, then actual unary/
streamed requests for both doors and the public model. Cover native/foreign/
stale/failed history, stateless reasoning, valid identities and normalized call/
result pairing, media/file-ID downgrade, all-system lifting/nonempty input,
default gateway instructions exactly once, strict-tool opt-ins, raw precedence,
forced store/ciphertext and identity/account/session headers.

Azure Responses now uses `OpenAIConfig.uri(path)` with no deployment, per the pin;
do not restore the independent URL concatenator. Its Chat deployment URL remains
separate. Copilot's deleted serializer/parser and OAuth-key aliases stay deleted.

Generic/custom Responses fallback and public typed/WebSocket readers need explicit
retirement or registered follow-ups before the adoption guards can be signed off.
Native indexed decoder/writer projection, response-only stripping, citations,
the nine remaining Responses decoder/history cells and original 14 Chat cells
are still owed. Finish all four gates, no-codegen build, ledger/live-plan updates
and one atomic feature commit before moving on.
