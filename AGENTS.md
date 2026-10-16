# AGENTS

## Resuming A Session (read first)

`plans/parity.md` is the single source of truth for where the port stands. Start
at its **Where we are** block for the current focus and next feature, then:

1. Skim `git log --oneline -10` and `git status` (the tree should be clean apart
   from an unrelated pre-existing `shard.lock` update).
2. Confirm a clean baseline: `crystal tool format --check src spec`,
   `ameba src spec`, `crystal spec`.
3. Take the next unchecked feature from `plans/v43.md`, port upstream tests
   first (red → green), satisfy the Required Workflow below, then refresh the
   **Where we are** block and commit as one atomic commit.

## Source Of Truth

- This repository ports Rust upstream behavior from `https://github.com/0xPlaygrounds/rig.git`.
- The pinned upstream checkout lives at `vendor/rig`.
- Current parity work targets the Rust crate at `vendor/rig/crates/rig-core`.
- The pinned upstream commit for this baseline is `654567eb64274fca00cab86cdd32c86b9913769e` (tag `v0.43.0`).

## Required Workflow

1. Treat upstream Rust behavior, tests, and fixtures as normative.
2. Update `plans/inventory/rust_port_inventory.tsv` before or alongside implementation.
3. Keep `plans/inventory/rust_source_parity.tsv` and `plans/inventory/rust_test_parity.tsv`
   in sync with the pinned upstream source.
4. Preserve upstream semantics before introducing Crystal idioms.
5. Work in small, focused units with **red-green TDD**: write a failing spec first,
   watch it fail, then make it pass with the minimal change. Do not write implementation
   before its test.
6. Run `make format`, `make lint`, and `make test` before closing work.

## File Organization

Follow Ruby/Crystal file naming conventions — one class per file, snake_case filename
matching the primary type it defines:

- `class CompletionRequest` -> `src/crig/completion/completion_request.cr`
- `struct InMemoryVectorStore` -> `src/crig/vector_store/in_memory_store.cr`
- spec mirrors the source path: `spec/crig/completion/completion_request_spec.cr`

Do not grow monolith files:

- Do not add new top-level types to a `src/crig/*.cr` file that already defines multiple
  classes/structs/enums; give each type its own file.
- Do not add new `describe` blocks to a spec file larger than a few hundred lines; split
  them into per-type spec files under `spec/crig/`.
- When touching an existing large file, prefer splitting it (with green tests after each
  move) over appending to it.

## Parity Commands

```bash
./scripts/ensure_parity_plan.sh . vendor/rig/crates/rig-core rust auto 0
./scripts/verify_parity_adversarial.sh . vendor/rig/crates/rig-core rust 'crystal spec' 'cargo test -p rig-core'
```

## Release Process

Versions are tracked via annotated git tags and `CHANGELOG.md`. On each release:

1. Add a `## vX.Y.Z (date)` entry to the top of `CHANGELOG.md` with `### Added/Changed/Fixed`.
2. Bump the `version:` field in `shard.yml` to match the release version `X.Y.Z`.
3. Commit (e.g. `deps:`/`chore:` for code, `docs: CHANGELOG vX.Y.Z`).
4. Create an annotated tag: `git tag -a vX.Y.Z -m "vX.Y.Z: <summary>"`.
5. Push the branch and the tag: `git push origin main && git push origin vX.Y.Z`.
