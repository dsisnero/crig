# Resuming Work

This is the first thing to read in a new session. It takes a few minutes to get
back to a known-good state.

## 1. Read where we are

- `plans/parity.md` — start at the **Where we are** block, which is ordered for
  a cold start: **Pick up here** (the next feature, its recipe, and the small
  gaps found but not yet fixed), then the ordered **Next up** list, the **Gate
  baseline** with its expected numbers, the **Crystal porting gotchas**,
  per-phase **Chunk status**, and finally the recent **Last landed** commits
  (the full history is `git log`). Do not re-derive state from git history.
- `plans/v44.md` — the detailed v0.44.0 checklist. Look up the item **Pick up
  here** names rather than taking its first `[ ]` leaf (see step 4).
- `plans/inventory/rust_port_inventory.tsv` — the per-symbol ledger (status +
  Crystal references). Its `missing` rows lag the code — verify a candidate
  against `spec/` before trusting it:

  ```bash
  tail -n +2 plans/inventory/rust_port_inventory.tsv \
    | cut -f3 | sort | uniq -c
  ```

- **Re-pinning `vendor/`?** Stop and read
  [`AGENTS.md` → Re-pinning upstream](../AGENTS.md#re-pinning-upstream-a-new-release-tag)
  and `plans/parity.md`'s *Re-pinning upstream* section first: the bump is a
  release-sized change (path triage, declaration drift, a semantic sweep of the
  port, a ledger re-base, the cassette/ fixture check), not a refresh.

## 2. Confirm the drive and the working tree

This checkout lives on the external `extreme_ssd` volume, which has dropped
mid-run. Check the mount first; every `make` target fails confusingly without
it:

```bash
mount | grep extreme_ssd      # must list /dev/diskN sM on /Volumes/extreme_ssd
git log --oneline -10
git status
```

An `Input/output error`, a session whose working directory disappears, or a
`crystal` run that dies compiling its own temp binary is the volume, not the
code: remount with `diskutil mount /dev/diskN sM` (retry; First Aid if it
refuses), then re-run the gate. `make clean` removes cache/temp artifacts an
interrupted run leaves.

A completed feature is one atomic `port:` commit containing its source, tests,
inventory and plan updates. A later docs-only reset checkpoint may follow it;
read the feature hash and next item from `plans/parity.md` rather than assuming
a fixed pair of commits. The tree should be clean apart from the two unrelated pre-existing
modifications — `.env.enc.json` and `shard.lock` — never stage or commit them;
stage explicit paths. Finish or stash anything else before starting.

## 3. Confirm a clean baseline

```bash
make format
CRYSTAL_CACHE_DIR=/private/tmp/crig-gate-cache make lint test
make inventory
```

All four must pass before changing anything (`make inventory` checks the parity
ledger against the pinned upstream tree and that every `crystal_refs` file still
exists). They need **no credentials** —
every spec that exercises a `from_env` stubs the variable for its own example —
so a fresh login shell with no keys is a valid baseline. A *live* probe is the
one thing that needs a key: see [Environment](development.md#environment) for
which variable each provider reads and where to put it (`~/.zshenv`).
`ameba` and `crystal spec` compile the whole project, so give them long
timeouts; re-run a full `crystal spec` that aborted mid-run under machine load
(or because the external volume blinked) rather than treating the abort as a
failure.

The upstream checkout must also be pinned correctly:

```bash
git submodule status vendor/rig   # expect 2d1071e0e0c602f994e9d6cfd8cf5faea6f53650 (v0.44.0)
```

## 4. Pick the next feature

Read **Pick up here** at the top of `plans/parity.md`: it names the next
feature, the slice to start with, the files and seams that already exist, the
upstream cells to port first, and the small gaps found but not yet fixed. The
**Plan files** table repeats which plan is live, and **Next up** holds the
ordered queue beyond that. Do **not** start from the first `[ ]` leaf in
[`plans/v44.md`](../plans/v44.md): a deeper leaf can wait for several sessions
while shallower items land, so the plan's ordering, not the checkbox order, is the
queue — and each phase now opens with a **slice order** paragraph saying which
piece lands first and which files it touches.
For each feature:

0. **Sweep before you write** — the port already has more than the ledger says.
   Two of its implementations have landed twice (a Gemini embedding wire beside
   a legacy client doing the same call, and a test cell already ported a month
   earlier), so run this before the first edit:
   - **The ledger's `crystal_refs`, read not just counted.** Open every file and
     spec the rows you are about to touch name. A row that is `ported` may
     already cover the cell you are about to write.
   - **One grep for the endpoint and the type name**, over `src/`:
     `rg -n ':[a-z][A-Za-z0-9]*|<UpstreamType>' src/crig/providers/<p>/`
     A route action another file already names is either the same behavior (port
     it, do not add a second path) or a different operation over one RPC (say so
     in the sweep spec's allowlist).
   - **Semantic search when the name is not obvious.** With the `chiasmus` MCP
     server running (`tools.chiasmus`), ask what already implements the behavior:
     `chiasmus_search(query: "build a <provider> <endpoint> request body",
     files: [...that provider's files...])`. Ranked hits from two files are the
     duplicate shape. `chiasmus_graph(analysis: "dead-code")` after landing shows
     whether the new type is reachable from anything but specs — the pass that
     caught the Gemini wire.
   - **Never land a second implementation.** If the behavior exists, either
     replace it in the same slice or register its retirement with the upstream
     reference, the stand-in file and the specs that must stay green. The
     `spec/crig/duplicate_sweep_spec.cr` ratchets hold the mechanical half (a wire
     no file builds; one RPC served twice by one provider) and its allowlists name
     the work that empties them.
1. Read the upstream source under `vendor/rig/crates/rig-core` and the nearest
   upstream tests.
2. Port the tests first (red → green); never weaken assertions.
3. Satisfy the **Definition of done** in `AGENTS.md` (API, tests, the four
   gates including `make inventory`, inventory rows, `plans/parity.md` +
   `plans/v44.md` status and **Where we are** refresh, divergences — and any
   deferred behaviour registered as a Phase work item with its upstream
   reference, its stand-in file and the specs that must stay green).
4. Commit atomically with the `port: ...` message format from `AGENTS.md`.

## If the plan is split

`plans/parity.md` is the small live entrypoint: current state, next feature,
gate counts and links. Read it first, then open only the current phase item and
references relevant to the work. Its **Plan files** table links the live
`plans/v44.md` checklist and `plans/parity/v44-active.md` roll-up. Detailed
reference material lives under `plans/parity/reference/`; prior session and
feature records are indexed by `plans/parity/history/README.md`. Archived
counts and next steps are snapshots, never the current queue.

Keep the entrypoint under **200 lines / 16 KB**. Check
`wc -l -c plans/parity.md` after updating it; split details before crossing either
limit. Link new pages directly or through a topic index, mark their status, and
name the file/feature being worked on next. Do not read every archive when
resuming or append completed-feature narratives back into the entrypoint.

## Environment notes

- The checkout can live on an exFAT/network volume where macOS writes
  AppleDouble `._*` sidecars next to real files (including `._*_spec.cr` under
  `spec/`). Crystal, `ameba`, and `crystal tool format` globs hide dotfiles, so
  they are ignored; `.gitignore` covers them. When a tool does notice them —
  or after a git pack operation prints `non-monotonic index .../._pack-*.idx` —
  run `make scrub-sidecars` (it prunes `lib/`, `vendor/` and `.git`, because a
  full-tree `find` takes minutes on this volume).
- Keep generated scratch data under `./temp`; `make clean` clears `temp/`,
  `.crystal-cache/`, `bin/examples/`, the probe harness's root-level
  `.crig_probe_*.cr` files, and the sidecars above.
- `CRYSTAL_CACHE_DIR` defaults to `$(PWD)/temp/crystal-cache` through the
  `Makefile`.
- A full `make test` compiles the whole project: under heavy machine load it can
  sit silent for 30+ minutes before printing. That is not a failure until a
  re-run on a calmer machine fails.
- The external volume can unmount mid-run (`Input/output error`, or the session's
  working directory vanishing). Confirm `mount | grep extreme_ssd` before a
  gate, remount with `diskutil mount /dev/diskN sM`, and re-run. Nothing is lost
  when it happens: the tree is intact once the volume is back.
