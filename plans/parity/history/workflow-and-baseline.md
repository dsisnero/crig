# Workflow and baseline snapshot before the split

**Status: archived snapshot (2026-11-28).** Historical figures and next steps
are preserved as recorded; resume only from [the live roadmap](../../parity.md).

### Trajectory

v0.44.0's stack is cumulative: Phases 1–6 (`TYPED_OPTIONS`' `P1…P6` — make
room, `GenerationOptions`, the model catalog, typed provider options/extras, one
`raw` shape, citations and cost) are the substrate every provider wire encodes
against, so they block everything else. Phases 7–14 are the stream/history
surfaces and the provider rewiring, which largely do not block each other. Phase
15 is the non-core scope decision and Phase 16 is the corpus, reconciliation and
release gate. (The v0.43 trajectory — phases 1–7 the shared layer, 8–11 provider
follow-ups, 12–13 decisions and release — is closed and lives in
[`plans/parity/v43-active.md`](../v43-active.md).)

## Session continuity

`plans/parity.md` (this file) is the single source of truth for where we are;
do not re-derive state from git history. At the start of every session:

1. Read [Pick up here](../../parity.md#pick-up-here-next-session) first: it names the next
   feature and the slice to start with, the files and seams that already exist,
   the cells to port first, and the small known gaps found but not yet fixed.
   Then skim **Next up**, **Last landed** and the **Crystal porting gotchas**.
   Open [`plans/v44.md`](../../v44.md) for that item: its first unchecked leaf is not
   necessarily next (the plan's ordering is the queue). The generated
   inventory's `missing` rows lag the code — verify a candidate against `spec/`
   before trusting it.
2. Skim `git log --oneline -10` and `git status`. The last commit should be the
   previous feature (`port: ...`), committed atomically; `git status` should be
   clean apart from an unrelated pre-existing `shard.lock` update. Finish or
   stash anything else before starting.
3. Confirm a clean baseline: `crystal tool format --check src spec`,
   `ameba src spec`, `crystal spec` (all green).
4. Pick the next feature, port the upstream test(s) first (red → green), then
   satisfy the repository workflow in `AGENTS.md` and the rule below.
5. After the feature, refresh the **Where we are** block (current focus + next
   up) and the phase list, update the curated inventory if touched, and commit.

**Definition of done for every feature** (from `AGENTS.md`): upstream behavior
preserved; upstream tests (or characterization specs) added and passing; gates
green; parity docs/inventory updated; any intentional divergence documented.
Commit as one atomic commit whose body names the feature, the changed files,
the upstream reference (`upstream #NNNN`), and the gate results, so a new
session can resume from the commit alone.

**Deferring work to a later phase is not done until that phase owes it.** When a
feature lands with a behavior postponed to a later phase (a span from Phase 6, a
unified error from Phase 4, a packaging decision from Phase 12), the same commit
must add the work item to that phase's **Deferred into this phase** list in
`plans/v44.md`, naming the upstream reference, the source file that stands in
for it today, and the spec that will have to stay green. A comment at the source
is not enough on its own: the source is read while working on the feature, so it
is exactly the place a later session will not look.

**This file is already split.** The detailed phase lists live in
`plans/parity/<area>.md` and are linked from
[Plan files](../../parity.md#plan-files-status-and-what-is-being-worked-on), which also marks
each file complete/in-progress and names the file being worked on plus the next
one to start. Keep this file to the **Where we are** block (last landed, current
focus, next up, gotchas, gate baseline, phase status, plan-file index), session
continuity, and the baseline; when a section outgrows that, split it the same
way and update the index in the same commit.

## Upstream Baseline

- **Repository**: `https://github.com/0xPlaygrounds/rig.git`
- **Crates**: `crates/rig-core` (v0.44.0 also churns `rig-agent`, `rig-cassette`, `rig-ecs` and the satellites tracked in Phase 15)
- **Pinned upstream**: `2d1071e0e0c602f994e9d6cfd8cf5faea6f53650` (rig-core v0.44.0, tagged 2026-10-07); previous baseline `654567eb64274fca00cab86cdd32c86b9913769e` (v0.43.0)
- **Crystal release target**: `v0.44.0` (in progress); `0.43.0` is released and reconciled (the v0.43 ledger closed at 3,880 ported / 0 missing / 0 partial / 202 intentional divergences at the time of the pin).

## Remaining Gaps

- The curated ledger — `plans/inventory/rust_port_inventory.tsv`, **4,066 rows**
  against the pinned v0.44.0 tree — is the source of truth for each symbol's
  state. Its header says `# baseline=v0.44.0 (2d1071e0…)` and its rows are 3,172
  `ported`, 170 `intentional_divergence` and **724 `missing`**; each missing row
  names the phase that owns it, and the marker ceiling in
  `spec/crig/ledger_triage_spec.cr` records the bucket. The two generated
  manifests beside it (`rust_source_parity.tsv`, 2,688 items;
  `rust_test_parity.tsv`, 1,378 tests) are inputs it reconciles, not a second
  opinion: when they disagree, the curated row and its `crystal_refs` win.
- The v0.43.0 baseline is fully reconciled and must not be re-drained. The v0.44
  work is the five new subsystems (`TYPED_OPTIONS` `P1…P6`), the provider
  rewiring that consumes them, and the drain of the 827 registered rows (most
  are discovery renames awaiting a re-point, not new behavior).
- Upstream `rig-core`'s test suite has not been re-run side by side with
  `crystal spec` since the pin (the adversarial harness exists:
  `./scripts/verify_parity_adversarial.sh . vendor/rig/crates/rig-core rust 'crystal spec' 'cargo test -p rig-core'`),
  and it must be run against v0.44.0 before the release gate.
- Phase 16's corpus adoption and the release gate are the closing phase's own
  remaining items.

## Companion Crates Ported

| Crate | Status | Crystal Location |
|-------|--------|-----------------|
| `rig-memory` | ✅ Complete | `src/crig/memory.cr`, `src/crig/memory/policies.cr` |
| `rig-vectorize` | ✅ Complete | `src/crig/vector_store/vectorize.cr` |
| Others | ⬜ (separate repos) | — |
