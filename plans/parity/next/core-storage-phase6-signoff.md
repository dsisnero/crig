# Feature record: canonical storage and Phase 6 signoff (6C)

**Status: 6C.1 and 6C.2 landed (2026-12-04); the Phase 6 signoff audit remains.** Pin: rig-core
v0.44.0 (`2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`).

## Resume

Read `../../parity.md` **Where we are** / **Pick up here**, then audit Phase 6 in `../../v44.md`:
close the ledger/deferred rows this feature satisfied and keep the registered Phase 8/9/14/15 debt
listed. Run all four gates with `CRYSTAL_CACHE_DIR` off the repo volume. Never stage the unrelated
`.env.enc.json` or `shard.lock` changes.

## 6C.1 — canonical identity and reasoning storage

- One tagged `CallId` (`Provider`/`Local`) everywhere with its consumers: `ToolCall#id`,
  `ToolResult#call`, `WireIds`, `Block.call`, history/runtime/agent callers. `from_dual_wire`,
  `wire_call_id`, `ToolCall#provider` and every `local:`/`provider:` wire kwarg are gone.
- `Reasoning` is `{text, redacted, native}`; signatures, ciphertext and ids live in the provider
  item. `ReasoningContent`, `Issuer`, `SealedReasoning`, `providers/internal/thoughts.cr` and the
  typed `ReasoningDetail` retired with their specs and callers.
- `Text` keeps no portable `additional_params`: provider extras ride the block's provider item.
- Dead typed converters retired (DeepSeek/Mistral/OpenRouter/Perplexity/Venice typed replies and
  requests, the typed Responses completion model, OpenRouter's legacy stream,
  `reasoning_content_blocks`) with their specs; the surviving typed Responses chat spells ids
  through the pinned target-aware `WireIds`.
- Global guard `spec/crig/provider_replay_adoption_spec.cr` ports
  `tests/driver_adoption.rs::encoders_read_provider_items_only_through_replay`.

## 6C.2 — native Responses socket turns and the message-id axis

- `ResponsesCompletionModel#responses_wire` is the one wire a socket turn and an HTTP turn share;
  `#create_completion_request`/`#build_request` return the native body (`JSON::Any`).
- `ResponsesWebSocketSession` writes `response.create` from `ResponsesBody` (chaining
  `previous_response_id`), reads events as before, and folds the terminal document with
  `Crig::Providers::OpenAI.decode_terminal_response` — the wire's own decoder and fold through a
  one-frame transport — so both transports produce the same canonical reply.
- The typed Responses request encoder is deleted with its cells: `ResponsesRequestBuilder`,
  `InputItem`, `InputContent`, the typed input `Message`/`UserContent`/`SystemContent`/`ToolResult`/
  `InputAudio`/`AssistantContentType`/`OpenAIReasoning`/`CompletionRequest`, and the dead reply
  conversions (`to_completion_response`, `stamp_message_phase`, `native_text_extras`,
  `parse_completion_response`, `as_completion_response`, `finish_reason_for`).
- `message_id` retired everywhere: `ResponseIdentity` is `{response_id, provider_request_id}`,
  `Finish` states only its `response_id`, `CompletionResponse`/`StreamFinal`/`Streamed`/
  `StreamedTurn`/`PartialStreamedTurn`/`StreamedTurnOutcome` and the operation/agent/runner/serve
  consumers read `Origin.response_id`. `RawStreamingChoice`'s id event and `Out#message_id` are
  gone; decoders state the id in their `Finish`.
- Both global guards pass with an empty pending list (`provider_replay_adoption_spec.cr`,
  `runtime_fold_adoption_spec.cr`).
- Retirement of the typed *reply document* cluster (`CompletionResponsePayload`, `Output*`,
  `ResponsesUsage`, the typed request-option helpers) is registered in Phase 9 with full-width
  Usage; it is spec-pinned document decode today, not a live encoder or reader.

## Signoff audit (2026-12-04)

- Every `v44_phase5_reconciliation.tsv` `phase = 6` row is now `ported`, including
  `operation/completion.rs::func::origin` (the writer door `Wire::Out#origin`).
- The Phase 6 checklist still owns three un-triaged groups, and they are **not** storage or
  identity work, so Phase 6 cannot be signed off until they are implemented or reassigned:
  1. `src/structured_output.rs` (12 ledger rows): the shared output-tool policy
     (`OUTPUT_TOOL_NAME`, augmentation/reprompt builders, `output_tool_name(is_taken)`,
     `output_tool_callable`, missing-required-field check) used by the agent and ECS halves.
     Stand-in: `src/crig/agent/completion.cr`'s `DEFAULT_OUTPUT_TOOL_NAME`.
  2. `src/test_utils/history/tests.rs` (3 rows): the whole-reply/stream-fold agreement and
     position-compared rig-issued ids. Stand-in: `spec/support/history_parity.cr`,
     `spec/crig/completion/history_spec.cr`.
  3. `src/transcript.rs` (4 rows): `not_executed`, `is_empty_assistant_turn`,
     `assistant_text_from_choice` and the not-executed constant. Stand-in:
     `src/crig/transcript.cr`.

## Remaining for Phase 6 signoff

1. Implement or reassign those three groups above (each is small and independent), then close
   their ledger rows with exact cells. Keep every row they do not cover `missing` with its owning
   phase.
2. Keep these registered debts visible rather than claiming them: the OpenAI typed Chat wire
   vehicle and its cells (Phase 8), full-width provider JSON/Usage and the Responses document
   readers (Phase 9), nested effect-history numbers (Phase 14), missing Vertex/gRPC SDK consumers
   (Phase 15). Both Gemini `usage_of` rows stay missing.
3. Then activate Phase 7 (public streams and provider features), whose chunks already name their
   exit conditions.

## Evidence

- Gates at the 6C.2 commit: `make format`, `make lint` (790 files), `make test` (5,410 examples),
  `make inventory` (4,066 rows), plus `crystal build --no-codegen`.
- Key specs: `spec/crig/completion/{canonical_storage,call_id,message_round_trip,v42_message_compatibility,tool_call_identity,folded_response,stored_history_offsets}_spec.cr`,
  `spec/crig/providers/openai/responses_api/{websocket_script,websocket}_spec.cr`,
  `spec/crig/providers/openai/responses_terminal_spec.cr`,
  `spec/crig/{provider_replay_adoption,runtime_fold_adoption,serde_wall}_spec.cr`.
