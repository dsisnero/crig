# PR Workflow

Before opening or finishing a change:

1. Update docs to reflect the current codebase (no stale or generic content):
   - `CHANGELOG.md` — add `## vX.Y.Z (date)` at the top with
     `### Added/Changed/Fixed` for release work
   - `README.md` — update the feature table, examples, and file map if public
     APIs shifted
   - `docs/*.md` — keep architecture, coding guidelines, testing, and this file
     accurate
   - `shard.yml` — bump `version:` for release commits (`Crig::VERSION` reads it
     at compile time via a macro)
2. Update the parity ledger:
   - `plans/inventory/rust_port_inventory.tsv` — mark new ports and refresh
     stale notes
   - `plans/inventory/rust_source_parity.tsv` and
     `plans/inventory/rust_test_parity.tsv` — keep in sync with `vendor/rig`
   - `plans/parity.md` / `plans/v44.md` — refresh the **Where we are** block and
     check off the landed item
3. Run the quality gates:

   ```bash
   make format && make lint && make test && make inventory
   ```

4. Commit one atomic change with the `port: <feature>` message format from
   `AGENTS.md`. Non-port changes use a semantic prefix instead: `feat:`,
   `fix:`, `deps:`, `chore:`, `docs:`.
5. Record any intentional upstream deviation in this plan or the parity
   inventory with its upstream reference and an observable-behavior rationale
   (`crystal_idiom` / `crig_only`).
