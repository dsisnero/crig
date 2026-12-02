# Next feature: native completion streams and history

**Status: complete (2026-12-01).** Feature chunk 6A, revised 2026-12-01. This supersedes the
three-test slice 39 handoff. Read `plans/parity.md` and `../feature-chunks.md`.
Preserve unrelated `.env.enc.json` and `shard.lock`.
Pin: rig-core v0.44.0 (`2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`).

## Deliverable and stopping point

A caller can consume a native completion stream, commit or recover its tool
turn, and replay the resulting agent history with fold-owned origin, native
blocks, call identity and stop/failure policy intact. Malformed tool input keeps
its raw bytes and produces the pinned feedback. Cancellation/error/rollback must
not fabricate completed calls or preserve unsafe native replay.

Finish all of the following as one feature. The three original writer tests are
an early checkpoint; passing them alone does not complete this chunk. Continue
through actual public/runtime consumers, retirement and the runtime source guard.

## Work included

1. **Writer and serialization evidence.** Port the three exact original
   `operation/completion/tests.rs` opaque/restatement/read-back cells, preserving
   unknown items, individual JSON doors, native data and replay intent. The
   superseded [test detail](indexed-writer-restatement.md) supplies their exact
   names and existing fixtures. Reuse the indexed implementation; do not create
   another writer when the original assertions already pass.
2. **Public native streams.** Trace actual model/agent consumers of
   `src/crig/streaming{.cr,/wire_choices.cr,/parts_accumulator.cr}` and provider
   public stream bridges. Carry indexed events and native ends through the core
   stream protocol and replace the legacy reconstruction path for the consumers
   this feature migrates. Test actual unary/streamed model results rather than
   synthetic native attachments. Keep any provider-specific unadopted reader
   explicitly assigned to 6B; do not sign it off here.
3. **Malformed tool input and feedback.** Finish
   `src/driver/tests.rs::a_malformed_tool_input_is_kept_with_its_raw_text` and
   `src/transcript.rs::invalid_arguments_feedback`: preserve raw malformed/partial
   arguments through the driver/fold, public stream and runtime feedback.
4. **Agent history and recovery.** Migrate
   `src/crig/agent/run.cr`, `agent/run/streamed_driver.cr` and
   `completion/completion_response.cr::message` consumers to fold-owned turns,
   including accepted turns, continuation, partial failure, rollback and committed
   tools. Preserve origin/context, local/provider IDs, native completeness and
   unknown-finish policy. Remove the affected duplicate choice/history assembly.
5. **Integration proof and guard.** Port the actual runtime adoption guard
   `tests/driver_adoption.rs::runtime_turns_come_from_folds` and exact supporting
   runtime/driver cells. Assert public stream → tool/continuation → stored history
   → next prepared request behavior, with interrupted and malformed variants.
   Do not weaken the guard or add exemptions for the path being migrated.

## Reading and verification

Start with the four baseline gates using localhost mock access and
`CRYSTAL_CACHE_DIR=/private/tmp/crig-gate-cache`. Sweep each behavior with
`chiasmus_search`, read the hits and every ledger reference, then inspect the
pinned `driver.rs`, `operation/completion.rs`, `streaming.rs`, `transcript.rs`
and relevant runtime source/tests. Historical deferrals may describe code already
replaced; current source and exact assertions decide what remains.

Keep all native provider history/decoder/citation captures, indexed writer
sequence/lifecycle cases, changed-ID original, stored-history/identity specs,
`spec/crig/agent/{run_history,stream_tool_committed,folded_history}_spec.cr` and
streamed recovery/rollback specs green. Extend the tests first for real gaps.

Finish all four gates and the no-codegen build. Update the ledger and all three
live plans, retire migrated stand-ins, register any real remaining dependency
with upstream/stand-in/spec references, and commit the complete capability once.
Next is 6B's complete remaining provider-native round trips, not another isolated
writer-test stage. Provider-reader global signoff belongs to 6C after adoption;
full-width provider JSON/Usage and effect-memory envelopes keep Phases 9/14.

## Landed evidence

The draining WireChoices bridge is deleted. Its public consumers return core
streams; the agent consumes indexed events and uses the folded response for
history, partial rollback and continued turns. Unknown items and completed model
attempts are forwarded explicitly. Canonical-model usage/raw metadata and actual
tool-result identities survive delegation. Saved runtime messages/pending calls
retain native data and malformed argument text. Fifteen new cases and migrated
consumer/hook/error/concurrency assertions pass; seven original ledger rows close.
Runtime adoption is guarded; provider-reader signoff remains 6C. Full-width and
complete persisted runtime envelopes stay explicitly registered in Phase 7.

Next: [complete Cohere native Chat round trip](cohere-native-round-trip.md),
feature 6B.1. Do not resume this file as another three-test feature.
