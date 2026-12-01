# Next feature: original opaque/restatement writer cells

**Status: superseded as a standalone stage (2026-12-01).** These uncompleted
assertions are a checkpoint within [feature 6A](native-completion-streams.md),
not a separate slice 39 deliverable. Continue through that feature's runtime,
public stream, feedback, retirement and guard criteria before stopping.
Read `plans/parity.md` first. Preserve unrelated `.env.enc.json` and `shard.lock`.
Pin: rig-core v0.44.0 (`2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`).

## Scope and ownership

Reconcile the three original `opaque_stream` cells registered in Phase 7 against
the shared indexed writer and transcript JSON doors. This verifies the adopted
Phase 6 substrate; Phase 7 retains legacy API retirement and wider agent work.
Do not create another writer or claim these cells from canonical-only values.

Run four baseline gates with localhost mock access and
`CRYSTAL_CACHE_DIR=/private/tmp/crig-gate-cache`; never overlap compiles in one
cache. Sweep behavior with semantic search and read every ledger reference.
The Phase 5 reconciliation TSV is a dated audit; current ledger status governs.

## Original assertions and existing evidence

Read pinned `vendor/rig/crates/rig-core/src/operation/completion/tests.rs`:

- `a_restated_response_streams_the_same_blocks`: restated text and opaque native
  content end with exactly the original choice; every emitted item is an event.
- `restating_an_opaque_item_keeps_it`: restating opaque text changes no native
  fields or replay intent.
- `every_item_the_writer_emits_reads_back_on_its_own`: exact mixed reasoning,
  text, unknown payload, named call/fragments and opaque sequence; each individual
  item's JSON round trip and whole transcript must retain the upstream assertions.

Read port `src/crig/operation/completion.cr`, `operation/turn/indexed.cr`,
`wire/out{,/indexed}.cr`, `streaming/event.cr` and native assistant content.
Compare `spec/crig/operation/indexed_writer_spec.cr`, the original lifecycle,
sequence/routing and `spec/crig/streaming/event_spec.cr` cells before adding tests.
Reuse `spec/support/indexed_writer_{fixture,decoder,sequences}.cr` where appropriate;
its program runs through the actual driver, and its shape helper checks prefixes.
The full read-back case contains unknown items, so preserve them instead of using
an event-only helper that discards or rejects them. If an original already passes,
add/repoint exact evidence without manufacturing a source change. For a real
mismatch, establish a failing original assertion and fix the existing path.

## Keep green and finish

Keep all 16 original writer sequence cells, five lifecycle cases, changed-ID
original, indexed citations, all native provider decoder/history families and
actual driver captures green. Provider adoption, legacy public streams and both
global adoption guards remain open. Full UInt64 provider JSON/Usage stays Phase 9;
effect-memory envelope reading stays Phase 14. Keep the three boundaries distinct.

Run all four gates and the no-codegen build; update the three exact ledger rows
and all live plans, register any postponed behavior with upstream/stand-in/spec
references, and commit one atomic feature before starting another.
