# Next feature: original indexed-writer event sequences

**Status: complete (2026-12-01).** Phase 6 slice 38. All 16 exact original
cells pass on the existing indexed writer. The changed-ID original also migrates
to this path. Next: [opaque/restatement cells](indexed-writer-restatement.md).
Read `plans/parity.md` first. Preserve unrelated `.env.enc.json` and `shard.lock`.
Pin: rig-core v0.44.0 (`2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`).

## Scope and ownership

Reconcile the 16 original `indexed_writer` sequence cells registered in Phase 7
against the shared writer already adopted by four Phase 6 decoder families.
This is verification of the Phase 6 substrate. Phase 7 retains legacy slot API
retirement and wider agent scope. Do not create another writer, remove legacy
consumers piecemeal, or claim an original sequence from final-value assertions.

Run four baseline gates with localhost mock access and
`CRYSTAL_CACHE_DIR=/private/tmp/crig-gate-cache`; never overlap compiles in one
cache. Sweep behavior with semantic search, then read every ledger reference.
The reconciliation TSV is historical evidence; current ledger rows govern status.

## Original cells and implementation to read

Pinned `vendor/rig/crates/rig-core/src/operation/completion/tests.rs`:

- `a_boundaryless_run_continues_while_the_kind_stays_the_same`.
- `a_call_sent_whole_starts_streams_once_and_ends`.
- `a_call_that_never_names_a_tool_streams_nothing`.
- `a_named_call_starts_when_it_opens_and_streams_each_fragment`.
- `a_placeholder_null_never_replaced_streams_the_ended_arguments`.
- `a_placeholder_null_waits_for_the_real_arguments`.
- `a_reply_that_fails_mid_call_never_ends_the_call`.
- `a_restated_call_starts_with_its_name`.
- `a_started_call_keeps_the_name_its_start_stated`.
- `an_empty_or_null_id_names_no_call`.
- `blocks_keep_the_order_their_items_opened_in`.
- `fragments_before_the_name_wait_for_it_then_stream`.
- `index_less_fragments_with_new_ids_are_new_calls`.
- `index_less_id_less_fragments_open_a_call_once_the_last_is_whole`.
- `parallel_calls_interleave_under_their_own_parts`.
- `writing_to_an_item_that_is_not_open_is_an_error`.

Read the pinned writer in `operation/completion.rs` and port
`src/crig/wire/out{,/indexed}.cr`, `src/crig/operation/turn{,/indexed}.cr`,
`operation/block.cr`, `operation/call_fragment.cr`, `operation/completion.cr`
and `streaming/event.cr`. Compare all 15 characterization cases in
`spec/crig/operation/indexed_writer_spec.cr`, the five exact lifecycle cases in
`indexed_writer_lifecycle_spec.cr` and `spec/support/indexed_writer_fixture.cr`.
Also read existing completion/pending-call/fragment-reconciliation/stream event
specs named by the ledger. Check start names, reserved part indices, every delta,
end ordering, held null arguments, failure prefixes and optional-index ownership.
If an original already passes, add/repoint exact evidence without manufacturing
production changes. For a real difference, write a failing original assertion
first and fix the existing implementation in place.

## Keep green and finish

Retain native/canonical lifecycle, indexed citations, all configured native
decoder/history families and actual driver captures. The three opaque/restatement
original cells are separately registered Phase 7 debt; do not silently claim them
from these 16 sequences. Provider adoption, legacy public streams and both global
adoption guards remain open. Full UInt64 provider JSON/Usage remains Phase 9;
effect-memory envelope reading remains Phase 14.

Run all four gates and the no-codegen build; update exact ledger rows and all
three live plans, register any postponed behavior with upstream/stand-in/spec
references, and commit one atomic feature before beginning another.
