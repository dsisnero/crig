# Upstream re-pinning and ledger maintenance

**Status: maintained reference.** Read only when this topic is relevant.
Current work and gate counts live in [the roadmap](../../parity.md).

### Re-pinning upstream (the procedure and what has bitten us)

The ordered procedure lives in `AGENTS.md` → **Re-pinning upstream (a new release
tag)**. Read it before touching `vendor/`. This section keeps the lessons that
cost a session, so they are not rediscovered:

- **Sweep semantically after the bump, before planning anything.** The release's
  symbols are often already implemented in the port under another name: v0.44.0's
  `VectorSearchRequest` work turned out to be a *surface* change to
  `src/crig/vector_store/request.cr`, not a new type, because
  `chiasmus_search` found the existing one. A name grep alone would have produced
  a second request type. The sweep is step 4 of the AGENTS procedure for that
  reason.
- **The drift report is not a re-base input.** `vendor_drift.py` extracts with
  tree-sitter (`class`/`interface`/`function`/`method`), while this ledger is
  keyed on the repo's discovery vocabulary (`struct`/`enum`/`trait`/`func`/
  `method`); joining the two by id matches almost nothing. Use it for what the
  path count cannot say — which declarations moved, which ids still claim
  `ported` for something the release deleted (1,155 in v0.44.0), and which phase
  owns the additions (Phase 4's 424 `pub` declarations).
- **Moves need four keys, not two.** Matching a vanished id to a new one on
  (kind, name) alone hands one symbol's `ported` row to another: `func::parse`
  exists in a dozen modules. Area + file stem + kind + name is what worked, and
  even then some real moves (a provider file reorganized into `modality.rs`) are
  missed — those land as `missing` and are re-pointed by the owning phase, which
  is the safe direction to be wrong in.
- **Pin the parser to the ledger's vocabulary.** Regenerating the manifests with
  `auto` while the curated ledger was built by the regex discovery invites a
  whole-ledger mismatch; `PORT_PARSER=regex` plus the kind-vocabulary gate is the
  checked path. Migrating the repo's copied parity scripts (523 lines) to the
  skill's canonical library (872 lines, `# kinds=` scope header) is a reviewed
  change of its own, not part of a re-base.
- **A pin can delete the corpus your specs read.** v0.44.0 reshaped upstream's
  cassettes (85 → 66 `openai/` directories, #2720) and broke 17 cells with
  `No such file or directory`. The fix is the port's own copy plus local-first
  resolution (`spec/cassettes/`, `Crig::Cassette.path_for`), never deleting the
  cells.
- **Record the ratchet in the same commit.** A re-base legitimately re-opens the
  triage bucket (0 → 1,738 in v0.44.0); the ceiling moves with it, and every
  drain lowers it. A session that raises it to add rows has broken it.

### The ledger is current-state, not history

`plans/inventory/rust_port_inventory.tsv` is keyed to the **pinned baseline** in
its own header — today `# baseline=v0.44.0 (2d1071e0…)`. It is a join between two
trees that both churn, so it must be **re-based when the target release changes
and never appended across versions** — otherwise rows keep describing symbols
that no longer exist. The per-release history lives in
`plans/inventory/v<NN>_delta_triage.tsv` (added/modified/deleted, one file per
release, never edited afterwards); v0.44.0's is
[`v44_delta_triage.tsv`](../../inventory/v44_delta_triage.tsv) (369 paths) plus
[`v44_delta_symbols.tsv`](../../inventory/v44_delta_symbols.tsv) (6,097
declarations, each with the ledger status it had before the re-base).

`make inventory` (`scripts/check_port_inventory.rb`) is what keeps this honest.
It fails on a duplicate or invalid row, on a row naming an upstream symbol the
pinned tree lacks, on an upstream symbol no row mentions, and — the half that
rots fastest — on a `crystal_refs` entry whose **file does not exist**. Line
anchors (`path:12-18`) are advisory and are not compared: they rot within a
single release, so re-point them only when you touch the row.

The v0.43 re-base, measured against the previous ledger: 3,894 rows → 3,721.
1,622 carried over untouched, 807 were the same symbol in a new upstream file
(the note says `Moved upstream in v0.43: was <old id>`), 1,292 were marked
`missing` with a triage note (1,196 symbols new in v0.43, 96 ambiguous keys), and
2,272 rows went with the v0.42 symbols v0.43 deleted — their record is
`v43_delta_triage.tsv` plus git history. 380 rows lost their Crystal evidence to
the spec-monolith split and are now `in_progress` with the reason written down,
rather than claiming `ported` against a file that no longer exists.

The v0.44.0 re-base, measured the same way: **4,082 rows → 4,066**. 2,319 carried
over untouched, 9 moved (one with a kind change: v0.44 turns free functions into
inherent methods), **1,754 v0.43 ids left the ledger** because the pinned tree
has them nowhere — including the 25 rows that were `intentional_divergence` and
Together's 91 model constants — and **1,738 ids new to v0.44.0** are registered
`missing` with the phase that owns each file. That is 42% of the discovered ids
undecided, which is the honest number for a release that rewrote 221 of its 369
paths; the v0.43 release started from 1,292 such rows and drained them one family
at a time.

Three rules from the v0.43 re-base carried over: a moved symbol says
`Moved upstream in v0.44: was <old id>`; a symbol the tree no longer has leaves
the ledger with its record in the per-release artifact; and a row whose evidence
file moved is re-pointed (the `verify` door and Cohere's family are the two known
ones, both still open).

The path triage's per-declaration twin is
[`v44_delta_symbols.tsv`](../../inventory/v44_delta_symbols.tsv) (6,097 rows, from
the parity skill's `vendor_drift.py`; `source_id kind change visibility phase
ledger_status upstream_path`). It answers what the path count cannot, and what it
found decided the re-base's shape: **1,155 rows claimed `ported`/`partial` on a
declaration v0.44.0 removed or moved away** — 1,012 test ids (mostly deleted or
renamed provider test files), 105 `const`s and 38 methods. The largest single
cluster was `src/providers/together/completion.rs`, where upstream dropped 91
hand-written mirror types and model constants in favour of the
OpenAI-compatible wire (#2656); the port's copies have no upstream counterpart
and Phase 11 retires them. Those rows are gone from the ledger now — the artifact
keeps the declaration and the status it had, which is how the decision survives
without a `ported` claim the pinned tree cannot back.
