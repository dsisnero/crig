# Phase 15 — companion-crate scope decisions

Status: **complete** — 15A–15E landed (15D closed as excluded). Entry point:
[parity.md](../../parity.md) → **Pick up here**; Phase 16 (the release gate) is
next.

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

**Complete 2026-12-10.** Every crate in the release's inventory — the 28 under
`crates/` plus the three dev-only crates under `test-support/` — now has one
disposition in
[v44.md Phase 15](../../v44.md#the-decision-record-15a-2026-12-10), in the
repo's usual form: the crate, its disposition, the upstream boundary it stands
for, the file or shard that stands in today, and the spec that must stay green.
No code changed and no ledger row was added.

What the verification found (all re-derived from the pin, not carried over):

- every `src/**/*.rs` line count and every `v0.43.0..v0.44.0` churn figure was
  unchanged; three port-side figures were stale and are corrected in
  [companion_crate_porting.md](../../companion_crate_porting.md) (`src/crig`
  89,414 lines, `src/crig/agent` 5,940 with `agent.cr`, `src/crig/memory` 723
  with `memory.cr`);
- the `rig-http` `ws_client` stand-in had a path that does not exist
  (`src/crig/ws_client*`): the contract is
  `Crig::Providers::OpenAI::WebSocketConnection` with its handshake and
  transport beside it in `websocket.cr`;
- `rig-vectorize` was recorded as unported and excluded, but the port already
  carries a 505-line in-tree implementation (13A), so it is an internal
  namespace — with four request-path gaps (no threshold filter, no
  `VectorizeFilter#validate` call, no metadata-none hint on `top_n_ids`, no
  1,000-vector upsert batching) registered in **15E**, not claimed here;
- `rig-typesafeai` was recorded as excluded with "`evals.cr` is a stub"; it had
  already been ported (wire, typed answers, question DSL), so the row was wrong.
  Its missing piece — the `Jev` client facade — and the provider-neutral
  decision contract it now heads landed in the same session (below);
- `service-tests`, the inventory's third dev-only crate, gained the exclusion it
  was missing.

Exit condition met: a reader can open `plans/v44.md` Phase 15 and answer "what
happens to crate X, and what stands in for it today?" without opening the
vendor tree.

## The decision contract (landed 2026-12-10, ahead of 15B)

Read with [v44.md Phase 15](../../v44.md#the-decision-contract-and-rig-typesafeai-landed-2026-12-10).
`rig-typesafeai`'s vocabulary moved to `src/crig/decision/` (questions, answers
with their distributions, `Query`, validators, `EvaluationResult`) and its
transport stayed at `src/crig/providers/typesafeai/` (the wire, the operation,
the new `Jev` client). On top of it sits the one interface every decision API in
the port answers on — `Crig::Decision::Source#evaluate(state, query)`:

- `Typesafeai::Jev` (the hosted service),
- `Decision::EvalSource` (any `Crig::Eval` metric, so rig-core's `evals` is a
  decision source),
- `Decision::SourceEval` (a source as an eval metric),
- `Agent::Routing` (the deterministic model chooser, first slice of 15C).

Specs: `spec/crig/decision/*_spec.cr` (the moved vocabulary plus the two
bridges) and `spec/crig/providers/typesafeai/{wire,typed_evaluation,recorded_queries,jev}_spec.cr`.
Upstream cells added with the client: `preserves_http_error_metadata`,
`an_unbuildable_request_is_a_request_failure` (spelling adapted, recorded in
v44.md) and `recorded_mixed_batch` through `Jev#evaluate`.

## The deterministic model chooser (15C's first slice, landed 2026-12-10)

Read with [v44.md](../../v44.md#the-deterministic-model-chooser-landed-2026-12-10-15cs-first-slice).
Both agent kinds are now available per agent: without a hook, selection is the
pinned one; with `Agent#model_routing(policy)`, `Crig::Routing::Router` decides
deterministically before any provider call, and `Routing::Hook` records one
`RouteDecision` per turn. `Route`/`Policy`/`RouteDecision`/`KeywordMatch` are
informed by Chronicle's router (`chronicle/src/chronicle/routing.cr`); its
permissions, cost, context and fallback policy are deliberately not ported.
The router is also a `Crig::Decision::Source`, so a model choice is a typed
decision like a Jev answer.

Remaining for 15C: the rest of the reached `rig-agent` surface (tool server and
sink sync, runner hooks/interrupts, prompt-request drivers, history conformance
helpers) and `rig-memory`'s policies, still to be enumerated against the pin.

## 15B — `rig-cassette`'s contract

**Complete 2026-12-10.** The effect log's **contract**, not its corpus: a replayer beside the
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

## 15B — what landed (2026-12-10)

Read with [v44.md](../../v44.md#the-effect-log-and-its-replayer-15b-landed-2026-12-10).
`src/crig/cassette/effect_log/` now holds the crate's durable half: `Log` (+
`Header`, `Checkpoint`, `ProgramIdentity`, `RecordedStreamError`), the free
`stable_hash`, `canonical_local_ids` and `canonical_tool_args`, the `Recorder`
that `Serve::Recorder` needed, and the `Replayer` with `RequestCheck` and
`ReplayRefusals`. The provider HTTP half stays the spec harness
(`spec/support/cassette.cr` + `spec/cassettes/`); `fixtures/` and `tests/` were
not vendored. Cells ported from `effect_log/tests.rs` and its two hash/args
submodules: 30 examples across `spec/crig/cassette/effect_log/{log,recorder,replayer}_spec.cr`,
plus the `recorder_spec` that used to drive the spec-side journal — retired,
because the shipped recorder answers the same cells (the journal duplicated it).

Not ported, deliberately: the `http/` engine, the `agent`/`ecs` replay split,
and the corpus. `TYPED_OPTIONS` §13 is the crate's specification (named in the
v44 section rather than the ledger, which is keyed on `rig-core`).

One rig-core gap closed on the way: `EffectRecord#stream_origin`.

## 15C — `rig-agent` + `rig-memory`, the reachable runtime

**Complete 2026-12-10.** The per-group census is
[v44.md Phase 15](../../v44.md#the-agent-and-memory-surface-15c-landed-2026-12-10);
what it found:

- **already ported**: runner hooks and their whole action vocabulary, the
  prompt and typed prompt drivers, the run state machine, the streamed turn
  drivers, the memory policies, and the conformance helpers (as `spec/support/`);
- **the one reachable gap, now landed**: the tool server's `ManagedToolSink`
  sync — `ToolServer`/`ToolServerHandle#add_managed_tools`/`#reconcile_managed_tools`
  with generation tokens, the liveness skip, disconnect retirement and the
  refreshed-name ordering. `ManagedToolSink` became a marker module (a Crystal
  struct handle cannot inherit the abstract class), and `liveness_and_managed_spec`
  now drives the real registry instead of a spec-side sink;
- **a small extractor gap, landed**: `ExtractorBuilder.from_agent_builder`;
- **excluded, per group, with upstream paths**: `bus/**` (3,012 non-test lines —
  no scheduler here), `agent/engine.rs` + `agent/drive.rs` (2,718 — the bus engine
  loop), the tool server's snapshot leases (they exist to keep a retired
  generation served to bus snapshots), the bus-only model labels
  (`set_model_label`, `extractor#with_model_label`), `integrations/cli_chatbot.rs`
  (287), and the re-export plumbing (176).

## 15D — provider SDK companions (closed as excluded, 2026-12-10)

**Complete as an exclusion.** `rig-bedrock`, `rig-vertexai` and
`rig-gemini-grpc` stay conditional, and the sweep named no consumer: the only
occurrences in `src/` are the catalog-only ids and the Gemini family's shared
policy (which documents, but never transports, Vertex/gRPC), the specs pin the
catalog rows, `shard.yml` names only `mcp`, and the sibling Chronicle checkout
names none. The evidence is recorded in
[v44.md](../../v44.md#no-consumer-names-a-provider-sdk-15d-2026-12-10). A
consumer that appears re-opens its provider as a shard under 15E's template —
that is the legitimate outcome the plan names, not a deferral.

## 15E — vector-store shard cadence and the remaining exclusions

**Complete 2026-12-10.** The shard template (the five rules: depend on `crig`,
the driver is the shard's, the dialect is the shard's, its cells ship with it,
in-tree only for a wire) and the closed exclusions are in
[v44.md](../../v44.md#the-vector-store-shard-template-15e-2026-12-10).
`rig-typesafeai` is no longer an exclusion (it is ported); `rig-ecs`,
`rig-candle` and `rig-fastembed` keep their boundaries, as do the driver-bearing
stores.

The four `rig-vectorize` gaps 15A registered are closed with cells: the request
threshold (both readers), the filter validation before the query is embedded
(with upstream's `$unsupported_or` sentinel restored — the port had turned an OR
into an empty filter), the metadata-none hint on `top_n_ids`, and the
1,000-vector upsert batches. The first end-to-end cells also exposed two latent
bugs, both fixed: `Authorization` was a `Hash` where `HTTP::Headers` is required,
and `generate_uuid_v4` was called unqualified from the store.

**Deferred into 15E by 15A: `rig-vectorize`'s request path.** The upstream
store (`crates/rig-vectorize/src/lib.rs`) filters matches through the request's
threshold and calls `filter.validate()?` before querying, asks for no metadata on
`top_n_ids` (`ReturnMetadata::None`), and upserts in batches of 1,000 vectors.
The port's `src/crig/vector_store/vectorize.cr` does none of the four:
`top_n`/`top_n_ids` return every match, `VectorizeFilter#validate`
(`vectorize.cr:309`) is never invoked, `top_n_ids` omits the metadata hint, and
`insert_documents` sends one upsert per call. Stand-in file:
`src/crig/vector_store/vectorize.cr`; the spec that must stay green is
`spec/crig/vector_store/vectorize_spec.cr` (its cells must be extended, not
weakened, when this lands).

## Exit conditions

- Every crate in the inventory has a disposition with its boundary, stand-in
  and the spec that must stay green, recorded in `plans/v44.md` Phase 15.
- `rig-cassette`'s contract and the `rig-agent`/`rig-memory` reachable runtime
  are ported or explicitly excluded; no companion is a second implementation of
  behavior `src/crig` already has.
- `make format`, `make lint`, `make test`, `make inventory` and the no-codegen
  build pass; the ledger's `missing` count is left for Phase 16 to reconcile
  (94 at the time of writing; the triage ceiling is 93).
