# crig

> **How to resume:** read `plans/parity.md` first — the plan-files row names the
> live phase and **Pick up here** names the next feature with its files — then
> run the four gates (`make format`, `make lint`, `make test`,
> `make inventory`) to confirm a clean baseline. Keep `CRYSTAL_CACHE_DIR` off the
> repo volume; see that file's **Environment** section for the drive's failure
> modes. Details: [docs/resuming.md](docs/resuming.md). Do not re-derive state
> from git.

Crystal port of the Rust `rig-core` crate from
[0xPlaygrounds/rig](https://github.com/0xPlaygrounds/rig), vendored at
`vendor/rig` (release `v0.44.0`, commit
`2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`).

## Commands

```bash
make install        # shards install
make update         # shards update
make format         # crystal tool format --check src spec
make lint           # ameba src spec
make test           # crystal spec
make inventory      # verify the parity ledger against the pinned upstream tree
make clean          # temp/, .crystal-cache/, bin/examples/, probe scratch, sidecars
make scrub-sidecars # delete macOS AppleDouble ._* sidecars (exFAT/network volumes)
```

`make lint` and `make test` compile the whole project; give them long timeouts
(`ameba` is slow the first time), and re-run a full `crystal spec` that aborted
mid-run under machine load before treating it as a failure.

## Docs

- [Resuming work](docs/resuming.md)
- [Architecture](docs/architecture.md)
- [Development](docs/development.md)
- [Coding Guidelines](docs/coding-guidelines.md)
- [Testing](docs/testing.md)
- [PR Workflow](docs/pr-workflow.md)
- [Tools](docs/tools.md)

## Principles

1. Upstream Rust behavior, tests, and fixtures are the source of truth;
   `vendor/rig` wins over local preference.
2. Port behavior, not style — preserve upstream semantics before introducing
   Crystal idioms, and document every intentional divergence. A divergence is
   only acceptable when **(a) Crystal cannot express the upstream behavior**
   (no equivalent primitive, or the runtime forbids it), or **(b) Crystal does
   it better** for the user without changing observable behavior. "It is easier
   here", "the legacy shape already exists" and "we will align later" are not
   grounds for a divergence: either port it, or register the work item in the
   target phase's **Deferred into this phase** list with its upstream
   reference, the file standing in for it today, and the spec that must stay
   green.
3. Port upstream tests early (red before green) and never weaken assertions.
4. Track parity in `plans/parity.md` and `plans/inventory/`.
5. Commit one completed feature at a time, as one atomic commit.

## Public API direction

Follow the pinned vendor API directly. Do not retain old provider interfaces,
parser stacks or compatibility branches to keep existing callers working.
Migrate callers and behavior assertions in the same feature. Historical plan
entries that say to retain compatibility describe remaining migration debt;
remove those surfaces when their owning feature lands, rather than extending them.

## Source of truth

- Upstream repository: `https://github.com/0xPlaygrounds/rig.git`.
- Pinned checkout: `vendor/rig` (git submodule; see `.gitmodules`).
- Current parity target: the Rust crate at `vendor/rig/crates/rig-core`,
  release `v0.44.0`, commit `2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`.
- The ledger is a **current-state** artifact of the pinned baseline — re-base it
  when the target release changes, never append across versions; the per-release
  history lives in `plans/inventory/v<NN>_delta_triage.tsv` (added/modified/
  deleted symbols, one file per release, never edited afterwards).
- Detailed checklist: `plans/v44.md`. Per-symbol state:
  `plans/inventory/rust_port_inventory.tsv` (its `missing` rows lag the code —
  verify against `spec/` before trusting one).

## Session continuity (read this first)

`plans/parity.md` is the single source of truth for where we are. At the start
of every session:

1. Read `plans/parity.md`: the plan-files row names the live phase, **Pick up
   here** names the next feature with its files and the specs to keep green,
   and that file also holds the **Next up** queue, the **Crystal porting
   gotchas**, per-area chunk status and the gate baseline. Do not re-derive
   state from git history.
2. Skim `git log --oneline -10` and `git status`. The last commit should be the
   previous feature (`port: ...`); the tree should be clean apart from the
   unrelated pre-existing `.env.enc.json`/`shard.lock` changes. Finish or stash
   anything else.
3. Sweep for the behavior before planning the work, with **`chiasmus_search`**
   (the chiasmus MCP server; in Code Mode `tools.chiasmus.chiasmus_search`).
   It ranks by meaning, so it finds behavior filed under another name that a
   name grep misses: it is what showed that the OpenAI route-dispatching wire
   had already landed while one session's plan still queued it (2026-11-22). Ask
   what already implements the feature, scoped to the provider's own files:

   ```text
   chiasmus_search(query: "build a <provider> <endpoint> request body",
                   directory: "<repo>/src",
                   include: ["crig/providers/<provider>/**/*.cr"], top_k: 8)
   ```

   Then open the hits and grep their names. A hit for the symbol you were about
   to write means replace it or register its retirement (see
   [Definition of done](#definition-of-done-for-every-feature-required)), never a
   second implementation. If it times out (its embedding provider unreachable —
   it happened for a whole session on 2026-11-21) **or the `chiasmus` server is
   not connected at all** (the Code Mode catalog can drop the namespace for a
   session), fall back to `rg` plus every `crystal_refs` file the ledger rows
   name, and say in the commit that the sweep was name-based. After landing, its sibling
   `chiasmus_graph(analysis: "dead-code")` shows whether the new type is
   reachable from anything but specs.
4. Run `make format`, `make lint`, `make test` and `make inventory` before
   changes to confirm a clean baseline (keep `CRYSTAL_CACHE_DIR` off the repo
   volume — see that file's **Environment** section).

See [docs/resuming.md](docs/resuming.md) for the full resume checklist.

### Keeping `plans/parity.md` resumable

- `plans/parity.md` starts with a **Where we are** block (`Last landed`,
  `Current focus`, `Next up`, chunk status by area). Keep it accurate after
  every feature.
- Work items are feature-sized (roughly one branch/commit). Per-symbol state
  lives in `plans/inventory/`, not in the plan.
- Keep `plans/parity.md` under **200 lines / 16 KB**; check with
  `wc -l -c plans/parity.md` after updates. Keep only the live state, next
  feature, gate counts and links in that entrypoint.
- Before it crosses either limit, move details into linked files under
  `plans/parity/` (topic references or bounded history pages). Mark each split
  file's status and name the file/feature being worked on next. Resume by
  following only relevant links; do not load every archive or append long
  completed-feature narratives back into the entrypoint.

### Definition of done for every feature (required)

A feature is complete only when all of the following are true, and all of it is
committed as **one** atomic commit before starting the next feature:

1. the API surface is implemented, and **it is not a second implementation of
   behavior the port already has**: before writing a type for an upstream symbol,
   run `chiasmus_search` over `src/` for the behavior, then sweep `src/` for the
   endpoint action and the type name, and read every `crystal_refs` file the
   ledger rows name (see step 0 of
   [docs/resuming.md](docs/resuming.md)). If the behavior exists, replace it in
   the same slice or register its retirement with its upstream reference, its
   stand-in file and the specs that must stay green;
2. upstream tests (or equivalent characterization specs) were written first and
   pass, with no weakened assertions;
3. gates pass: `make format`, `make lint`, `make test`, `make inventory`;
4. parity inventory rows for the feature are updated
   (`plans/inventory/rust_port_inventory.tsv`, and the source/test manifests
   when the pinned upstream layout changed) and `make inventory` passes — it
   checks every row against the pinned tree *and* that each `crystal_refs` file
   still exists, which is the half that rots when files move;
5. `plans/parity.md`, `plans/parity/v44-active.md` and `plans/v44.md` statuses
   are updated and the **Where we are** block is refreshed (current focus + next
   up);
6. any intentional divergence is documented in the plan and/or the commit
   message, with its upstream source reference and an observable-behavior
   rationale;
7. any behavior postponed to a later phase is registered as a work item in that
   phase's **Deferred into this phase** list in `plans/v44.md` — with the
   upstream reference, the file standing in for it today, and the spec that must
   stay green — in the same commit. A source comment alone is not enough: the
   source is read while working on the feature, which is exactly where a later
   session will not look.

### Commit message

Start with `port:` and a one-line feature name, then bullets for what changed,
then the upstream revision and the gate results, so a new session can resume
from the commit alone:

```text
port: <feature>

- <what changed / new files>
- <divergence and why, if any>
- make format, make lint, make test: green

0xPlaygrounds/rig v0.44.0 (2d1071e0e0c602f994e9d6cfd8cf5faea6f53650)
```

Docs-only parity refreshes use `docs:` and releases use `feat:`/`fix:`/
`deps:`/`chore:` as in [docs/pr-workflow.md](docs/pr-workflow.md).

## File organization

Follow Ruby/Crystal file naming conventions — one class per file, snake_case
filename matching the primary type it defines:

- `class CompletionRequest` -> `src/crig/completion/completion_request.cr`
- `struct InMemoryVectorStore` -> `src/crig/vector_store/in_memory_store.cr`
- spec mirrors the source path: `spec/crig/completion/completion_request_spec.cr`

Do not grow monolith files:

- Do not add new top-level types to a `src/crig/*.cr` file that already defines
  multiple classes/structs/enums; give each type its own file.
- Do not add new `describe` blocks to a spec file larger than a few hundred
  lines; split them into per-type spec files under `spec/crig/`.
- When touching an existing large file, prefer splitting it (with green tests
  after each move) over appending to it.

## Parity commands

```bash
./scripts/ensure_parity_plan.sh . vendor/rig/crates/rig-core rust auto 0
./scripts/verify_parity_adversarial.sh . vendor/rig/crates/rig-core rust 'crystal spec' 'cargo test -p rig-core'
```

### SQLite ledger (`porting`, not the legacy parity skill)

Read the workflow from `../porting/skills/porting-parity/SKILL.md` and run the
`../porting/bin/porting` CLI (build it with `make build-full`). Do not route
ledger work through the legacy `cross-language-crystal-parity` TSV scripts or a
separate Chiasmus porting CLI.

`plans/inventory/rust_port_inventory.tsv` remains the curated source manifest.
The live ledger is the SQLite store under `plans/project/` (ignored in Git),
seeded from `plans/inventory/rust_baseline.json`; `porting.json` pins the roots,
the store and the file-backed planning scope
(`plans/inventory/rust_scope.json`). The rows cover
`vendor/rig/crates/rig-core`, tests included.

```bash
make porting-init        # create the store from the committed seed (once)
make porting-discovery   # re-scan the pin into plans/inventory/rust_discovery.json
make porting-seed        # re-base the curated TSV onto that scan, then import
make porting-audit       # ledger vs discovery + reference paths (must exit 0)
make porting-reconcile   # typed rust -> crystal report under plans/generated/
make porting-worklist    # structural gaps from the reconcile report
```

`reconcile` normalizes the planning scope into `porting.json`; run
`make porting-seed` after a pin or ledger change so the config scope matches
the seed. `PORTING_TARGET_EXCLUDES` lists Crystal files the tree-sitter grammar cannot
parse yet (`typed_extraction_incomplete`): `getter end`/`property end` uses a
keyword as a declaration name. Remove a path from that list once the grammar
handles it.

`PORTING_BIN` and `PORTING_GRAMMAR_DIR` default to the sibling `../porting`
checkout. Re-run `make porting-init` after `porting-seed` rewrites the seed
(delete `plans/project/` first); ongoing work updates rows with `porting update`
instead of reseeding. After a vendor bump, re-run `make porting-discovery
porting-seed porting-init porting-audit`; rows whose Rust item was macro-generated (see
`plans/inventory/rust_migration.json`) cannot be discovered and stay in the TSV
until upstream stops generating them.

### Re-pinning upstream (a new release tag)

A vendor bump is a release-sized change, not a refresh. In order:

1. Check out the new tag in `vendor/rig` (`git -C vendor/rig checkout <tag>`),
   verify with `git submodule status`, and update the pin in this file,
   `README.md`, `plans/parity.md` and the docs that name it.
2. Record the **path** delta (`git diff --name-status <old>..<new> --
   crates/rig-core`) as `plans/inventory/v<NN>_delta_triage.tsv`, one phase per
   path, with its method in `plans/v<NN>_phase_0_triage.md`. **The tree wins over
   the changelog**: work that landed and was superseded inside the release is not
   a work item.
3. Record the **declaration** delta with the parity skill's `vendor_drift.py`
   (`plans/inventory/v<NN>_delta_symbols.tsv`). Treat it as a report, not a
   re-base input: its kinds are tree-sitter's and the curated ledger's are the
   discovery's, so it is joined by name, never copied.
4. **Sweep the port before planning any of the release's behavior** —
   `chiasmus_search` over `src/`, scoped with `include` so the scan stays under
   its file cap. A released symbol often already exists in the port under another
   name; the sweep is what stops a second implementation, and a hit means replace
   it or register its retirement (step 3 of the resume checklist).
5. Re-base `plans/inventory/rust_port_inventory.tsv` onto the new tree: carry a
   row only for an id the tree still has; match a move on **area + file stem +
   kind + symbol name** (a bare kind-and-name match re-points rows at other
   symbols — exactly the mis-pointed evidence the refs spec catches) and record
   `Moved upstream in v<NN>: was <old id>`; drop a vanished id with its record in
   the two artifacts above; register a new id `missing` with the phase that owns
   its file. Never append across versions, and move the triage ratchet in the
   same commit.
6. Regenerate the manifests with `PORT_PARSER=regex` (the vocabulary the ledger
   is keyed on) and run the skill's curated-kind gate
   (`check_kind_vocabulary.py`) before trusting them.
7. Check what the pin deleted **besides code** — cassettes, goldens, fixture
   corpora the specs read. A pin that removes them must not delete cells: give
   the port its own copy (`spec/cassettes/` is the precedent) and resolve the
   local copy first.
8. Open `plans/v<NN>.md` and `plans/parity/v<NN>-active.md`, then run the four
   gates. (v0.44.0 is the worked example: `plans/parity.md`'s *Re-pinning
   upstream* section records what bit us.)

## Release process

Versions are tracked via annotated git tags and `CHANGELOG.md`. On each release:

1. Add a `## vX.Y.Z (date)` entry to the top of `CHANGELOG.md` with
   `### Added/Changed/Fixed`.
2. Bump the `version:` field in `shard.yml` to match the release version `X.Y.Z`
   (`Crig::VERSION` reads it at compile time).
3. Commit (e.g. `deps:`/`chore:` for code, `docs: CHANGELOG vX.Y.Z`).
4. Create an annotated tag: `git tag -a vX.Y.Z -m "vX.Y.Z: <summary>"`.
5. Push the branch and the tag: `git push origin main && git push origin vX.Y.Z`.
