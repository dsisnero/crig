# Next feature: canonical storage and Phase 6 signoff (6C)

**Status: in progress — 6C.1 landed (2026-12-04); 6C.2 and signoff remain.** Finish native core
storage and retire obsolete identities, issuer/metadata and positional readers with their actual
consumers. Pin: rig-core v0.44.0 (`2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`).

## Resume and scope

Read `../../parity.md`, Phase 6's live deferrals in `../../v44.md` (especially the canonical
reasoning/identity rows and `CompletionResponseRepr` retirement), and the Phase 6 rows of
`../../inventory/v44_phase5_reconciliation.tsv`. Run all four baseline gates with the cache
off-volume and localhost access. Never stage the unrelated `.env.enc.json` or `shard.lock`
changes.

The 6B family queue is complete through Gemini Interactions (6B.5); 6C.1 landed the core
identity/reasoning storage half. Older backlog paragraphs may still name already-retired provider
paths: semantic-search the actual source and inspect every referenced caller before planning
replacements.

## What 6C.1 landed (2026-12-04)

- **One call identity.** `CallId` (tagged `Provider(ProviderCallId)` / `Local(LocalCallId)`)
  everywhere: `ToolCall#id`, `ToolResult#call`, `WireIds` keyed by it, `Block.call(CallId, name)`,
  `AssistantContent.tool_call(id, name, args)`. `from_dual_wire`, `wire_call_id`, `ToolCall#provider`
  and every `local:`/`provider:` wire kwarg are gone.
- **Canonical reasoning storage.** `Reasoning` is `{text, redacted, native}`; signatures, ciphertext
  and provider ids live in the provider item. `ReasoningContent`, `Issuer`, `SealedReasoning`,
  `providers/internal/thoughts.cr` and the typed `ReasoningDetail` are retired with their specs;
  the Responses decoder builds canonical `Reasoning` + item, and telemetry reads `text`.
- **Canonical text/items.** `Text` keeps no portable `additional_params`: provider extras ride the
  item it was decoded from (`native`), which the Responses/chat decoders stamp.
- **Typed-converter retirement.** Dead typed completion/perplexity/venice/DeepSeek/Mistral/OpenRouter
  reply+request structs, the typed Responses completion model, `OpenRouter`'s legacy stream and
  `reasoning_content_blocks` are deleted with their specs; the surviving typed Responses chat now
  spell ids through the pinned `WireIds` (target-aware).
- **Global guard.** `spec/crig/provider_replay_adoption_spec.cr` ports
  `tests/driver_adoption.rs::encoders_read_provider_items_only_through_replay`: no provider file may
  read `native_item`/`stale_item`/`.native` outside `replay`. One registered entry remains — the
  typed Responses encoder in `responses_api.cr` (websocket session) — and the spec fails if that
  entry goes stale.

## Remaining: 6C.2 (next) and signoff

1. **Retire the typed Responses encoder.** Move `ResponsesWebSocketSession` onto the pinned native
  `ResponsesInput`/`ResponsesBody` (the wire's own doors), then delete
  `ResponsesRequestBuilder`/`InputItem`/`OutputReasoning`/`AssistantContent`(typed) and their
  remaining cells. Delete the guard entry in the same commit; the guard must fail if it stays.
2. **Retire the `message_id` axis.** `ResponseIdentity` holds `message_id`, and
  `Finish`/`CompletionResponse`/`Streamed`/`StreamedTurn` carry it. The pin keeps only
  `origin.response_id` + `provider_request_id`; migrate `spec/crig/completion/v42_message_compatibility_spec.cr`
  and the operation/agent/serve callers, then drop the field.
3. **Audit and sign off.** Re-read every Phase 6 ledger/deferred row (both Gemini `usage_of` rows stay
   missing for Phase 9's numeric boundary), update all three live plans and inventory, run the four
   gates plus the no-codegen build and both global guards, then activate Phase 7.

## Concrete source and original tests

- Pinned `completion/message.rs`, `message/{identity,native}.rs`,
  `completion/request.rs::CompletionResponseRepr`, `operation/completion.rs` and
  `tests/driver_adoption.rs::{runtime_turns_come_from_folds, encoders_read_provider_items_only_through_replay}`.
- Port-side: `src/crig/completion/{call_id,provider_call_id,local_call_id,reasoning,tool_call,tool_result,text,completion_response}.cr`,
  `completion/message/`, `completion/history/`, `operation/turn/`, `wire/out.cr`,
  `providers/openai/wire/chat/{history_encoder,user_encoder}.cr`.
- Keep green: `spec/crig/completion/{message_round_trip,v42_message_compatibility,tool_call_identity,
  folded_response,stored_history_offsets,canonical_storage,call_id}_spec.cr`, native
  lifecycle/history specs, `operation/fragment_reconciliation_spec.cr`,
  `agent/{folded_history,native_stream_round_trip,native_stream_history}_spec.cr`,
  `effect/outcome_spec.cr`, `phase_2_response_metadata_spec.cr`, every provider
  native/public/history test, `serde_wall_spec.cr`, `runtime_fold_adoption_spec.cr` and
  `provider_replay_adoption_spec.cr`.

## Exit and remaining phase ownership

Store/read/replay current native messages and responses with exact original
shape/identity/fingerprint/failure assertions. Retire every affected old reader and writer,
keep both global adoption guards passing, audit all Phase 6 ledger/deferred rows, update all three
live plans and inventory, run four gates/no-codegen build, and commit one atomic feature. Activate
Phase 7 only after the actual Phase 6 exit holds.

Full-width provider JSON/Usage is Phase 9 (both Gemini `usage_of` rows stay missing); independent
GenerateContent media reply readers also stay there. Nested effect-history numeric storage stays
Phase 14; missing Vertex/gRPC SDK consumers stay Phase 15. This feature does not waive those
registered assertions.

## Live checkpoint (inside the same feature)

Baseline at the 6C.1 commit: all four gates green — 791 lint files / 5,447 examples / 4,066 rows;
loopback mock servers only, no credentials. Compiler caches and new logs stay on the CrigCoreCache
RAM volume (the system disk is full); `CRYSTAL_CACHE_DIR` never points at the repo volume, and the
wrapper in `/Volumes/CrigCoreCache/bin` disables debug symbols without skipping assertions, and the
RAM volume is detached once the gates finish.
