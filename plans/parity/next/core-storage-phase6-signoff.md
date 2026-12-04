# Next feature: canonical storage and Phase 6 signoff (6C)

**Status: not started.** Finish native core storage and retire obsolete identities,
issuer/metadata and positional readers with their actual consumers. This is one
feature-sized signoff, including the provider-reader audit and original guards.
Pin: rig-core v0.44.0 (`2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`).

## Resume and scope

Read `../../parity.md`, Phase 6's live deferrals in `../../v44.md` (especially
canonical reasoning/identity and CompletionResponseRepr retirement), and the
Phase 6 rows of `../../inventory/v44_phase5_reconciliation.tsv`. Run all four
baseline gates with the cache off-volume and localhost access. Never stage the
unrelated `.env.enc.json` or `shard.lock` changes.

The 6B family queue is complete through Gemini Interactions (6B.5). Older backlog
paragraphs may still name already-retired provider paths: semantic-search the
actual source and inspect every referenced caller before planning replacements.
Any remaining live completion reader uncovered by the global audit belongs in
this signoff; do not hide it behind an allowlist or declare the phase complete.

## Concrete source and original tests

- Pinned `completion/message.rs`, `message/{identity,native}.rs`,
  `completion/request.rs::CompletionResponseRepr`, `operation/completion.rs` and
  `tests/driver_adoption.rs::encoders_read_provider_items_only_through_replay`.
- Port `src/crig/completion/{reasoning,tool_call,tool_result,completion_response}.cr`,
  `completion/message/`, `completion/history/`, `operation/turn/` and `wire/out/`.
  The old `Issuer`, raw metadata envelopes and provider-call dual identity are
  migration debt, not compatibility requirements. Follow callers into actual
  provider models, runtime metadata and persisted effects before retiring them.
- Keep `spec/crig/completion/{message_round_trip,v42_message_compatibility,
  tool_call_identity,folded_response,stored_history_offsets}_spec.cr`, native
  lifecycle/history specs, `operation/fragment_reconciliation_spec.cr`,
  `agent/{folded_history,native_stream_round_trip,native_stream_history}_spec.cr`,
  `effect/outcome_spec.cr`, `phase_2_response_metadata_spec.cr` and all provider
  native/public/history tests green. Migrate assertions for shapes upstream
  deleted to its exact current shapes in the same feature; do not weaken them.
- Preserve the actual native `Driver::Model` agent consumer added in 6B.5:
  `src/crig/agent/{completion,runner}.cr` accepts call/stream operation models;
  `providers/gemini/interactions_api/native_public_spec.cr` executes its streamed
  tool and replays native history, rather than introducing a provider wrapper.

## Exit and remaining phase ownership

Store/read/replay current native messages and responses with exact original
shape/identity/fingerprint/failure assertions. Retire every affected old reader
and writer, implement the global provider-reader guard and preserve the existing
runtime-fold guard. Audit all Phase 6 ledger/deferred rows before signoff; update
all three live plans and inventory, run four gates/no-codegen build, and commit
one atomic feature. Activate Phase 7 only after the actual Phase 6 exit holds.

Full-width provider JSON/Usage is Phase 9 (both Gemini `usage_of` rows stay
missing); independent GenerateContent media reply readers also stay there.
Nested effect-history numeric storage stays Phase 14; missing Vertex/gRPC SDK
consumers stay Phase 15. This feature does not waive those registered assertions.
