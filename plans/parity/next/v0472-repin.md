# v0.47.2 re-pin

Status: adopted (2026-12-14). The vendor moved from rig-core v0.44.0
(`2d1071e0`) to **v0.47.2** (`681638ff4d5d9dc84b115568947da9396a055a5c`).
This page is the handoff for the porting batch it creates.

## Ledger

- Store migrated through `refresh` + `migrate`: **3,517 rows**,
  **3,503 ported**, **14 missing** (new declarations with no predecessor).
- The migration carried 3,456 survivors and 47 reviewed identity moves, retired
  480 rows, and inserted 61 additions (47 carried decisions, 14 new).
- Artifacts: `plans/generated/parity/rust/refresh-v0.44.0-v0.47.2/`
  (`old_manifest.json`, `new_manifest.json`, `refresh.json`, `proposal.json`,
  `scope.json`, `migrate-request.json`, `stale-completion.json`).
- Audit: 3,517 tracked / 3,517 discovered / 0 missing / 0 stale / 0 errors.
- The store export (`plans/inventory/rust_baseline.json`) is the seed now. The
  legacy `rust_port_inventory.tsv` is frozen; `make porting-seed-legacy` is
  pre-adoption only.

## Next port batch

`stale-completion.json` lists **106 declarations** whose upstream signature
changed while the ledger says `ported` (`update` cannot replace that status):
79 types, 22 methods, 5 functions. Start with the catalog surface, then
providers:

1. `src/catalog/{catalog,spec,row}.rs` — `Catalog` and its `get`/`resolve`,
   `Compat`, `ModelSpec`, `ReasoningSupport`, `Accepts`, `Native`.
2. `src/completion/history.rs`, `src/completion/options.rs` —
   `Accepts`, `Native`, `GenerationOptions`.
3. `src/client/*.rs` — provider clients whose completion signatures moved
   (`Cohere.completion`, …).
4. The remaining types/methods from `stale-completion.json` by priority 0.

For each: change `src/crig/…` and its spec, then re-verify the row
(`verify` + `complete`) once the evidence profile is configured. Do not demote
via `update`; the recorded status stays until a new receipt certifies it.

## Also open

- Triage the 14 new `missing` rows (decide port or documented divergence).
- Reconcile/worklist after the batch: `make porting-reconcile`,
  `make porting-worklist`.
- The queue is code-first: ledger edits only when a row's status/references
  change; no TSV maintenance.

## Gates

```bash
make porting-audit
make test
PORTING_GRAMMAR_DIR=../porting/grammars ../porting/bin/porting reconcile --typed \
  --config porting.json --source-language rust --target-include src
```
