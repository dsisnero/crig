# Phase 15 — companion-crate scope decisions

Status: **in progress**. Next feature: **15A, the companion-crate decision
record**. Entry point: [parity.md](../../parity.md) → **Pick up here**.

Pin: rig v0.44.0 at `2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`
(`vendor/rig`). The crate inventory (role, source size, rig dependencies, v0.44
churn, what the port has today), the per-crate pros/cons and the reasoning for
the order live in
[companion_crate_porting.md](../../companion_crate_porting.md). **This file is the
execution record; the phase section in [v44.md](../../v44.md#phase-15--non-core-companion-crates-scope-decisions)
holds the decisions.**

The fact the phase turns on: `rig-core` depends on no companion (only
`rig-derive`, `rig-http`, `rig-reqwest`, `rig-tungstenite`), so "the reachable
contract" means reachable from a consumer this port serves — a shard
(`crig-sqlite`, `crig-postgres`, `mcp`), the spec/cassette surface, or a named
downstream — never from core's API.

## 15A — the decision record (first feature)

Every crate the release churns gets **one** disposition in `plans/v44.md`
Phase 15, in the repo's usual form: the crate, its disposition, the upstream
boundary it stands for, the file or shard that stands in today, and the spec
that must stay green. No code changes beyond the ledger rows.

Work items:

1. Read `plans/companion_crate_porting.md` and confirm each row's data against
   the pinned tree (`crates/*/Cargo.toml`, `git diff --numstat
   v0.43.0..v0.44.0`). Sizes and churn are re-derived data, not claims: if a row
   moved, fix the row.
2. Write the disposition table into `plans/v44.md` Phase 15:
   - **internal namespace, already stood in:** `rig-http` (`src/crig/http_client`,
   `ws_client`, `wasm_compat.cr`), `rig-derive` (`rig_tool` macro in
   `src/crig/tool.cr`; `Embed`/`ContextValue` recorded as having no Crystal
   macro equivalent), `rig-reqwest` / `rig-tungstenite` (stdlib transports),
   `rig-test-support` (`spec/support/**`);
   - **shard:** `rig-sqlite` → `crig-sqlite`, `rig-postgres` → `crig-postgres`,
   `rig-rmcp` → the `mcp` shard + `src/crig/tool/rmcp.cr`;
   - **conditional, port on a named consumer:** `rig-bedrock`, `rig-vertexai`,
   `rig-gemini-grpc`;
   - **excluded with the boundary named:** `rig-ecs`, `rig-candle`,
   `rig-fastembed`, `rig-typesafeai`, and the remaining vector stores
   (`lancedb`, `qdrant`, `mongodb`, `neo4j`, `milvus`, `scylladb`, `surrealdb`,
   `s3vectors`, `vectorize`, `helixdb`), plus the dev-only
   `rig-history-conformance`;
   - **in progress:** `rig-cassette` (15B), `rig-agent` + `rig-memory` (15C).
3. Check the ledger rows the decision names: every foundation row must name an
   existing ref (`make inventory` proves it), and a crate disposition that adds
   no symbol must not add a row. The 94 `missing` rows are **Phase 16's**
   reconciliation (mostly upstream test modules whose cells the port carries
   under other names), not this phase's: do not port them here.
4. Gates: `make format`, `make lint`, `make test`, `make inventory`, and the
   no-codegen build.

Exit condition: a reader can open `plans/v44.md` Phase 15 and answer "what
happens to crate X, and what stands in for it today?" without opening the
vendor tree.

## 15B — `rig-cassette`'s contract

Port the effect log's **contract**, not its corpus: a replayer beside the
shipped `Recorder` interface (`src/crig/serve/recorder.cr`), the verify rules,
and the provider HTTP record/replay split dropped (the port has no ECS).
Keep the port's own `spec/cassettes/` and the journal in `spec/support/
journal_recorder.cr`; do **not** vendor `crates/rig-cassette/fixtures`
(261 MB) or its `tests` (90 MB). The pin's `TYPED_OPTIONS` acceptance group is
already the specification Phases 2–6 satisfied — name it in the ledger as the
crate's specification.
Keep green: `spec/crig/effect/{effect_record,outcome,…}_spec.cr`,
`spec/crig/observe/{observation_log,adapter_publication}_spec.cr`, and the
cassette replay cells.

## 15C — `rig-agent` + `rig-memory`, the reachable runtime

Enumerate what the port's consumers reach (serve handlers, effect replay,
cassette, MCP's tool sink, the agent runtime at `src/crig/agent`, memory at
`src/crig/memory`) and port only those gaps: the tool server and its
`ManagedToolSink` sync, runner hooks and interrupts, the prompt-request drivers,
history conformance helpers, and the memory policies. Record the unreached
remainder of the 39,820-line upstream crate as excluded, per symbol group.

## 15D — provider SDK companions (conditional)

`rig-bedrock`, `rig-vertexai`, `rig-gemini-grpc`: one wave per provider, each
behind a named consumer, each starting from a shard. If no consumer names one,
15D closes as the recorded exclusion 15A already wrote — that is a legitimate
outcome, not a deferral.

## 15E — vector-store shard cadence and the remaining exclusions

Write the shard template from the two worked examples (`crig-sqlite`,
`crig-postgres`: driver, query dialect, `VectorSearchRequest` path,
`VectorStoreIndex` contract), then close the exclusions (`rig-ecs`,
`rig-candle`, `rig-fastembed`, `rig-typesafeai`) with their boundaries.

## Exit conditions

- Every crate in the inventory has a disposition with its boundary, stand-in
  and the spec that must stay green, recorded in `plans/v44.md` Phase 15.
- `rig-cassette`'s contract and the `rig-agent`/`rig-memory` reachable runtime
  are ported or explicitly excluded; no companion is a second implementation of
  behavior `src/crig` already has.
- `make format`, `make lint`, `make test`, `make inventory` and the no-codegen
  build pass; the ledger's `missing` count is left for Phase 16 to reconcile
  (94 at the time of writing; the triage ceiling is 93).
