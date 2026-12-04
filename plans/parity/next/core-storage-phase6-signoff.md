# Feature record: canonical storage and Phase 6 signoff (6C/6D)

**Status: complete (2026-12-04). 6C.1, 6C.2 and the final checklist feature 6D are
landed, and Phase 6 is signed off.** Pin: rig-core v0.44.0
(`2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`).

## Resume

Phase 6 is closed; resume from `../../parity.md` **Pick up here** (Phase 7). Read this file
only for 6C/6D evidence or before touching one of the registered Phase 8/9 debts. Run all
four gates with `CRYSTAL_CACHE_DIR` off the repo volume. Never stage the unrelated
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

## Signoff audit and the final checklist groups

- Every `v44_phase5_reconciliation.tsv` `phase = 6` row is `ported`, including
  `operation/completion.rs::func::origin` (the writer door `Wire::Out#origin`).

**6D — structured-output policy, transcript helpers and the history restatement matrix
(2026-12-04).**

- `src/crig/structured_output.cr` is `Crig::StructuredOutput`, the shared model-facing policy:
  `OUTPUT_TOOL_NAME`, `OUTPUT_TOOL_DESCRIPTION`, `AUGMENTATION_SEPARATOR`, the output-tool and
  prompted augmentations, `reprompt_text_answer`, `reprompt_missing_fields`,
  `output_tool_name(is_taken)`, `output_tool_callable`, `missing_required_fields` and
  `text_satisfies_schema`. `PreparedCompletionRequest.build` adopts it for the collision-safe
  name (reserved against the pre-filter set), mode resolution against that name, the preamble
  augmentation (with the pinned `augment_preamble` switch), the pinned default description and
  the real-tool conflict refusal; `AgentRun#finalize_turn` uses the pinned reprompts, the
  missing-field feedback as a tool result, and the blank/text checks. Retired copies:
  `Crig::DEFAULT_OUTPUT_TOOL_NAME`, `Crig.output_tool_callable`,
  `Crig.tool_choice_permits_output_tool`, `Crig.pick_output_tool_name`,
  `AgentRun#missing_output_fields`, `#text_ok?`, and the runner's `"Structured output"` default.
- `Crig::Transcript` gains `not_executed`, `is_empty_assistant_turn` (the blank rule) and
  `assistant_text_from_choice`; `invalid_call_feedback` builds plain tool results like the pin,
  which retires the extra `tool_result_for` surface, and the run's private
  `choice_text`/`empty_choice?` copies delegate to the module.
- `spec/support/history_fold.cr` is the wire-agnostic restatement harness on
  `Crig::Driver.decode_frames` (upstream `test_utils/history.rs`): a whole reply and its stream
  fold into one turn, a dropped block disagrees, and rig-issued call ids compare by position
  (`spec/crig/history_fold_spec.cr`). All 35 upstream `history_tests.rs` cells were already ported
  by slices 29–36 / features 6B.1–6B.5.
- Ledger: 18 rows moved `missing → ported` (11 `structured_output.rs`, 3
  `test_utils/history/tests.rs`, 4 `transcript.rs`), the triage ratchet moved 342 → 324, and the
  transcript rows' evidence was refreshed.

## Handed on (registered debt, not claimed)

- **Phase 8:** the OpenAI typed Chat wire vehicle and its cells.
- **Phase 9:** full-width provider JSON/Usage and the typed Responses document readers
  (`CompletionResponsePayload`/`Output*`/`ResponsesUsage`); both Gemini `usage_of` rows stay
  missing for the numeric boundary.
- **Phase 14:** nested effect-history numbers. **Phase 15:** missing Vertex/gRPC SDK consumers.

## Evidence

- Gates at the 6D commit: `make format`, `make lint` (791 files), `make test` (5,426 examples),
  `make inventory` (4,066 rows), plus `crystal build --no-codegen`.
- 6D specs: `spec/crig/structured_output_spec.cr`,
  `spec/crig/agent/{prepared_completion,output_retry,completion,agent_builder,rejects_forced_tool_choice}_spec.cr`,
  `spec/crig/history_fold_spec.cr`, `spec/crig/transcript_spec.cr`.
- 6C specs: `spec/crig/completion/{canonical_storage,call_id,message_round_trip,v42_message_compatibility,tool_call_identity,folded_response,stored_history_offsets}_spec.cr`,
  `spec/crig/providers/openai/responses_api/{websocket_script,websocket}_spec.cr`,
  `spec/crig/providers/openai/responses_terminal_spec.cr`,
  `spec/crig/{provider_replay_adoption,runtime_fold_adoption,serde_wall}_spec.cr`.
