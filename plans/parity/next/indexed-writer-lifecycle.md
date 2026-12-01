# Next feature: original indexed-writer native lifecycle cells

**Status: complete (2026-12-01).** Phase 6 slice 37; all five original cells
pass on the existing indexed writer. Evidence:
`spec/crig/operation/indexed_writer_lifecycle_spec.cr`. No production change
was needed. Next: [original writer sequences](indexed-writer-sequences.md).
Read `plans/parity.md` first. Preserve unrelated `.env.enc.json` and `shard.lock`.
Pin: rig-core v0.44.0 (`2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`).

## Scope and first actions

The indexed writer landed in Phase 6 slice 28 and now serves Chat, Responses,
Messages and Gemini REST. Fifteen existing writer cases characterize the new
surface, but five original native-lifecycle rows still lack exact evidence.
Reconcile and port those original cells as one feature; fix actual writer/history
differences in place. Do not create another writer or copy an existing cell
without checking its original assertions.

Run the four baseline gates with localhost mock-server access and
`CRYSTAL_CACHE_DIR=/private/tmp/crig-gate-cache`; never overlap compiles in one
cache. Repeat semantic search over the writer, native content and shared history,
then read every referenced ledger source/spec file.

## Read before choosing red proof

- Pinned `vendor/rig/crates/rig-core/src/operation/completion/tests.rs`:
  `deltas_merge_into_the_item_signatures_concatenate_and_unknown_fields_survive`,
  `empty_text_survives_only_with_a_provider_item`,
  `a_reused_call_id_is_renamed_and_loses_its_item`,
  `blocks_from_the_first_unfinished_item_on_replay_canonically`,
  `a_call_sent_without_an_id_keeps_its_item_only_where_the_item_has_an_id_slot`.
  The sixth original lifecycle cell, no-finish failure, already has slice 4
  evidence; verify it rather than writing another version.
- Pinned `operation/completion.rs`, `completion/history.rs`, native message
  primitives and `test_utils/history.rs` for the precise writer/replay contract.
- Port `src/crig/wire/out{,/indexed}.cr`, `operation/turn{,/indexed}.cr`,
  `operation/block.cr`, native content and `completion/history/`.
- `spec/crig/operation/indexed_writer_spec.cr` already covers native ordering,
  edits before/after consumption, completeness frontiers, opaque blocks,
  partials, id reuse, fragments, redaction/images and local identity. Also read
  `operation/{completion,pending_calls,indexed_citations}_spec.cr`, shared
  history/native-content specs and the ledger refs.
- `plans/inventory/v44_phase5_reconciliation.tsv` identifies the original rows
  and their old standing files. It is historical audit evidence, not a current
  claim that the indexed API is still absent. The curated ledger is current.

First red proof must expose an unmet original assertion on the existing writer
or replay path. If the original already passes under an equivalent case, add or
repoint exact evidence rather than manufacturing a source change. Never weaken
native/canonical, id-slot, ordering or event-consumption assertions.

## Keep green and finish

Retain all configured native decoder/history, citation, whole/streamed document
and real-driver captures. Gemini slice 36 contributes 28 new cases in
`providers/gemini/wire/{native_decoded_history,native_terminal,generate_content_citations}_spec.cr`.
Its native reader replaces the configured typed/slot/issuer path. Public typed
Gemini/Interactions consumers stay Phase 9; full UInt64 provider raw JSON/Usage
and the exact huge-range corpus also stay explicitly missing there. Effect-memory
UInt64 stored-envelope reading stays Phase 14; companion Vertex/gRPC scope stays
Phase 15. Do not merge these independent boundaries into writer lifecycle work.

The remaining 16 original writer sequence tests are registered under the Phase 7
writer audit; decide their next feature after these five lifecycle cells land.
Other provider-native adoption and legacy stream/slot retirement still need
actual consumers. Both global adoption guards remain open.

Finish all four gates, no-codegen build, exact ledger updates, all three live
plans and the next bounded handoff; commit one atomic feature before proceeding.
