# Companion-crate porting: recommendations (rig v0.44.0)

**Status: planning reference for Phase 15.** Read with
[Phase 15 in v44.md](v44.md#phase-15--non-core-companion-crates-scope-decisions);
the decisions themselves now live in that section's
[15A decision record](v44.md#the-decision-record-15a-2026-12-10), and the data
below was re-derived against the pin when it was written. Current port state and
gates live in [parity.md](parity.md).

Data below is from the pinned tree, `vendor/rig` at rig v0.44.0
(`2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`). "LOC" is `crates/<name>/src/**/*.rs`;
"churn" is `git diff --numstat v0.43.0..v0.44.0` per crate (files changed,
lines added/removed). Sizes and churn age with the pin: re-derive them on a
vendor bump; re-base this table rather than appending to it (same rule as the
ledger).

## The rule, and the fact that decides most of it

Phase 15's rule (from `plans/v44.md`): split only for an optional/heavy
dependency or an independent release cadence; otherwise an internal namespace;
port the **reachable contract only**; keep the upstream crate names as internal
namespaces so a later physical split stays mechanical.

The fact: **`rig-core` depends on no companion.** Its only rig dependencies are
the four foundation crates (`rig-derive`, `rig-http`, `rig-reqwest`,
`rig-tungstenite`), and every companion consumes `rig-core` (some also
`rig-agent`, `rig-cassette`, `rig-ecs`). So "reachable from the parity target"
cannot mean "reachable from core's API" — no companion is. It has to mean
**reachable from a consumer this port actually serves**: a shard that ships
(`crig-sqlite`, `crig-postgres`, the `mcp` shard, `tracing`), the port's own
spec/cassette surface, or a downstream runtime someone can name. Everything else
is a second codebase, not a port.

Three further facts shape the order:

- **`rig-cassette` is the release's real churn.** 6,676 changed files and 2.37M
  deleted lines, almost all `fixtures/` (261 MB) and `tests/` (90 MB): the
  cassettes are regenerated, not evolved. Its *src* (15,632 lines) is the part
  with contract value.
- **Five crates are foundation, and three are already in the port**:
  `rig-http`'s transport contracts (`src/crig/http_client`), `rig-derive`'s
  `#[rig_tool]`/`Embed`/`ContextValue` (the port's `rig_tool` macro; the two
  derives have no Crystal macro equivalent), and the transport backends
  (`reqwest`/`tungstenite`) are stdlib/Crystal choices, not crates.
- **The port's ecosystem already owns two satellite patterns**: `crig-sqlite`
  and `crig-postgres` are separate shard repositories (registered in Phase 9/13
  notes), and `mcp` (`dsisnero/mcp.cr`) is the MCP SDK `rig-rmcp` wraps. The
  satellite decision is therefore *already made* for those; Phase 15 records it,
  it does not re-litigate it.

## Inventory

| Crate | Role | LOC | Depends on (rig) | v0.44 churn | In the port today |
| --- | --- | ---: | --- | --- | --- |
| `rig-core` | providers, completion, wire, effect, serve, observe, telemetry | 116,827 | derive, http, reqwest, tungstenite | 371 files, +66k/−58k | **ported** (`src/crig`, 89,414 lines) |
| `rig-agent` | classic agent runtime: runner, hooks, tool server, history | 39,820 | core | 66 files, +5.6k/−21k | **ported (reachable)**: `src/crig/agent*` (5,981), `src/crig/tool*` (2,664), `src/crig/routing*` (483); `bus/**`, the engine loop, the snapshot leases and the CLI integration are excluded (15C) |
| `rig-cassette` | effect-log + HTTP record/replay/scrub/verify; fixtures | 15,632 | core, agent, ecs, reqwest, test-support | 6,676 files, +203k/−2.37M | **ported (effect log)**: `src/crig/cassette/effect_log/` (`Log`, `Recorder`, `Replayer`); the HTTP half is the spec harness (`spec/support/cassette.cr`, `spec/cassettes/`); the `agent`/`ecs` split and the corpus are not ported |
| `rig-ecs` | rig inside a Bevy `World`: effects as entities, driver as a system | 11,744 | agent, cassette, core, reqwest | 67 files, +1.8k/−5.9k | none |
| `rig-candle` | local Candle LLM (Llama/SmolLM2/Qwen3) + YOLOv8 pose | 8,775 | agent, core | 19 files, +1.3k/−1.0k | none |
| `rig-bedrock` | AWS Bedrock provider (SigV4, runtime) | 5,402 | agent, core | 47 files, +5.4k/−6.2k | none |
| `rig-sqlite` | SQLite vector store | 5,056 | core | 4 files, +192/−159 | **shard**: `crig-sqlite` |
| `rig-rmcp` | MCP tools as dynamic tools, managed tool-sink sync | 2,250 | agent, core | 8 files, +75/−30 | shard `mcp` + `src/crig/tool/rmcp.cr` |
| `rig-vertexai` | Vertex AI provider (Google auth, gRPC/REST) | 2,171 | agent, core, ecs | 26 files, +1.8k/−2.8k | none (Gemini REST wire stands in) |
| `rig-typesafeai` | TypeSafe Jev judgments | 2,112 | core, reqwest | 4 files, +38/−3 | **ported**: the question/answer vocabulary under `src/crig/decision/`, the Jev wire and client under `src/crig/providers/typesafeai/` |
| `rig-gemini-grpc` | Gemini gRPC API | 2,038 | agent, core | 22 files, +2.1k/−2.0k | none (REST wire) |
| `rig-memory` | conversation memory policies (sliding window, token budget) | 2,017 | agent, core | 5 files, +37/−1.1k | partial: `src/crig/memory` + `memory.cr` (723) |
| `rig-lancedb` | LanceDB vector store | 1,423 | agent, core | 8 files, +256/−410 | none |
| `rig-derive` | proc macros: `Embed`, `ContextValue`, `rig_tool` | 1,105 | — | 16 files, +165/−373 | `rig_tool` macro in `src/crig/tool.cr`; derives unported |
| `rig-vectorize` | Cloudflare Vectorize store | 865 | core | 4 files, +35/−13 | **ported (in-tree, partial)**: `src/crig/vector_store/vectorize.cr` |
| `rig-neo4j` | Neo4j vector store | 768 | core | 6 files, +37/−20 | none |
| `rig-tungstenite` | bundled websocket backend | 736 | http | 3 files, +39/−1 | Crystal `HTTP::WebSocket` |
| `rig-reqwest` | bundled HTTP transport | 705 | http, tungstenite | 1 file | Crystal `HTTP::Client` (`src/crig/http_client/native.cr`) |
| `rig-postgres` | PostgreSQL vector store | 659 | core | 5 files, +163/−77 | **shard**: `crig-postgres` |
| `rig-qdrant` | Qdrant vector store | 533 | core | 3 files | none |
| `rig-scylladb` | ScyllaDB vector store | 513 | core | 5 files | none |
| `rig-milvus` | Milvus vector store | 511 | core | 5 files | none |
| `rig-mongodb` | MongoDB vector store | 471 | core | 3 files | none |
| `rig-surrealdb` | SurrealDB vector store | 465 | core | 6 files | none |
| `rig-s3vectors` | AWS S3 Vectors store | 419 | core | 4 files | none |
| `rig-helixdb` | HelixDB store | 283 | core | 4 files | none |
| `rig-fastembed` | FastEmbed embedding adapter | 159 | core | 4 files | none |
| `rig-http` | transport contracts (`http_client`, `ws_client`, `wasm_compat`) | 2,591 | — | 2 files | **ported** (`src/crig/http_client`, the `WebSocketConnection` contract in `src/crig/providers/openai/responses_api/websocket_connection.cr`, `wasm_compat.cr`) |

Dev-only, `vendor/rig/test-support/`: `rig-test-support` (20,722 lines — mock
clients, trace capture, recorders), `rig-history-conformance` (4,693 — the
replayed-history acceptance suite three provider crates dev-depend on),
`service-tests` (106).

## Recommendations

### A. Port the reachable contract into `crig` (internal namespaces)

**`rig-test-support`** — already effectively ported as `spec/support/` (62
files: `TraceCapture`, `HttpTransportSpecClient`, `MockStreamingClient`,
`LocalServer`, cassette replay, span capture). Phase 15 only audits it against
the pin's surface and names it the stand-in.
*Pro:* the harness is what makes every other companion's cells reproducible.
*Con:* upstream ships it as a crate consumers can use; the port's is spec-only,
so a downstream that wants it would copy it.

**`rig-cassette` — the contract, not the fixtures — landed (15B).** Ported: the
effect log (`Log`, `Recorder`, `Replayer`) with its checkpoint envelope and
verification rules. Not ported: the provider HTTP recorder/replayer (the spec
harness does that for this port) and the `agent`/`ecs` split. Do **not** vendor
`fixtures/` (261 MB) or `tests/` (90 MB); the port keeps its own
`spec/cassettes/` (the precedent recorded in AGENTS.md) and its own cells.
*Pro:* this is the crate three companions depend on for their suites, and its
`TYPED_OPTIONS` acceptance group is already the specification Phases 2–6
satisfied — the contract is load-bearing, the corpus is not.
*Con:* a recorder is an API a host wrote against; the port ships an interface
(`Recorder`) and a journal in specs, so a "port" here means finishing that
interface's replayer, not adding a dependency.

**`rig-agent` and `rig-memory` — the reachable runtime contract — landed (15C).**
Ported: the tool server with its `ManagedToolSink` sync, the runner's hook
surface, the prompt-request drivers (unary and streamed), the history
conformance helpers (as spec support) and the memory policies. Excluded with
their paths: the bus, the bus-driven engine loop, the snapshot leases and the
CLI integration.
*Pro:* the port already has partial versions (5,098 + 566 lines) and every
runtime story (serve handlers, cassettes' agent replay, MCP's tool sink) flows
through them; leaving them partial keeps three features half-connected.
*Con:* 39,820 upstream lines include a large UI- and tokio-shaped surface
(executors, channels, spans) with no Crystal counterpart; "the reachable
contract" is maybe a third of it, and the rest must be recorded as excluded,
not silently dropped.

### B. Keep as separate shards (the decision already made)

**`rig-sqlite` → `crig-sqlite`; `rig-postgres` → `crig-postgres`; `rig-rmcp` →
`mcp` + `src/crig/tool/rmcp.cr`.** These are the pattern for anything with a
heavy or optional driver dependency (SQLite native lib, libpq, an MCP SDK):
a shard that depends on `crig`, not a copy inside it. Phase 15 records each with
its upstream boundary and the shard that stands in, and Phase 16 does not wait
for them.

### C. Provider SDK companions: conditional

**`rig-bedrock`, `rig-vertexai`, `rig-gemini-grpc`** each bring an auth or
transport runtime (SigV4, Google OAuth, protobuf/gRPC) rather than a wire
format. The port already carries the *wire* equivalents inside core (Bedrock's
Converse shape is not ported; Gemini's REST wire is; Vertex's Gemini-family
policy is shared with it).
*Pro:* a downstream on Bedrock/Vertex can only use the port through them.
*Con:* each is a new transport stack (gRPC has no Crystal stdlib support; a
shard would have to choose a third-party protobuf runtime), and the release
churns all three heavily (47/26/22 files), so they would need their own
maintainer cadence.
**Recommendation:** port only on a named consumer; until then record each as an
excluded boundary whose wire format lives in core and whose auth/transport is
the consumer's.

### D. Exclude, with the boundary recorded

- **`rig-ecs`** — a Bevy `World` integration. Bevy has no Crystal counterpart;
  the port's `serve` + `effect` already state the same one-step fold the ECS
  system drives. Exclude the crate, keep the fold.
- **`rig-candle`, `rig-fastembed`** — local model runtimes. They bind to
  Rust ML libraries (candle, ONNX); Crystal has no equivalent, and a provider
  must be a wire in this port. Exclude.
- **`rig-typesafeai`** — a hosted judgment service (TypeSafe Jev) — was in this
  list and is **not** excluded after all: the port had already carried its wire,
  its typed answers and its question DSL, and 15A's re-derivation caught the
  stale "`evals.cr` is a stub" note. It is now the worked example of the
  decision contract: its vocabulary lives at `src/crig/decision/` and its
  transport at `src/crig/providers/typesafeai/`.
- **The remaining vector stores** (`lancedb`, `qdrant`, `mongodb`, `neo4j`,
  `milvus`, `scylladb`, `surrealdb`, `s3vectors`, `helixdb`) — each is a driver
  plus a query dialect. The port's `VectorStoreIndex` and the two shard
  precedents are the contract; each store is added as a shard when a consumer
  needs it, never vendored. (`rig-vectorize` is **not** in this group: it has no
  driver dependency and the port already carries it in-tree at
  `src/crig/vector_store/vectorize.cr`; 15A recorded it as an internal namespace
  and registered its four request-path gaps in 15E.)
- **`rig-http`/`reqwest`/`tungstenite`** are already answered by Crystal's
  stdlib and the port's `http_client` plus its `WebSocketConnection` contract;
  no crates to port.

## Porting order

Order is dependency-first, then consumer-first. Each wave is independently
shippable and has an exit condition.

**Wave 0 — foundations (audit, not new work).** Confirm the four foundation
crates are fully stood in: `rig-http`'s three modules (done), `rig-derive`'s
`rig_tool` (done) and its two derives (documented as having no Crystal macro
equivalent; `Embed`/`ContextValue` are hand-written or macro-generated at the
call site), and the transport backends (stdlib). *Exit:* this table's "in the
port today" column names a file or a shard for every foundation crate.

**Wave 1 — the test/cassette contract.** Finish `rig-cassette`'s reachable
contract on top of `spec/support` and `src/crig/observe`: a `Replayer` beside
the `Recorder`, the verify rules, and the agent/ecs replay split dropped
(the port has no ECS). Keep the port's own cassette corpus. *Exit:* the port's
recorded-corpus cells (`spec/cassettes`, the observation/effect replays) run
through the shipped interface, and the TYPED_OPTIONS acceptance cells already in
the specs are named in the ledger as the crate's specification.

**Wave 2 — the agent/memory runtime.** Close the gap between `src/crig/agent`
and `rig-agent` for what serve/effect/cassette/MCP reach: tool server and sink
sync, runner hooks and interrupts, prompt-request drivers, history conformance
helpers; and finish `rig-memory`'s policies. *Pro order:* every later wave's
consumer story runs through this, and the port already owns the two seams
(`serve`, `effect`). *Exit:* each reached upstream symbol has a ledger row and a
cell; the unreached remainder is recorded as excluded with its upstream path.

**Wave 3 — provider SDK companions, on demand.** Bedrock, Vertex, Gemini gRPC:
one wave per provider, each behind the shard pattern, each starting from a
named consumer. *Exit:* a consumer shard compiles against `crig` and the wire
format lives in core.

**Wave 4 — vector-store satellite cadence.** Document the shard template
(`crig-sqlite` and `crig-postgres` as the two worked examples: a driver, the
query dialect, the `VectorSearchRequest` path, and the `VectorStoreIndex`
contract), then add stores only as consumers appear. *Exit:* the template and
the two shards are named in Phase 15; no store is ported speculatively.

**Wave 5 — exclusions recorded.** `rig-ecs`, `rig-candle`, `rig-fastembed`,
`rig-typesafeai`: one paragraph each in Phase 15 with the upstream path, the
port's stand-in, and the spec that must stay green.

## Cross-cutting risks

- **Proc macros have no Crystal equivalent.** `rig-derive`'s three macros map
  three ways: `rig_tool` is a Crystal macro already; `Embed` and
  `ContextValue` are derive-style and must be hand-written per type or
  generated by a macro at the definition site. Record which types need which.
- **Serde derives are `JSON::Serializable`.** Already the port-wide pattern, and
  the reason several wire types derive rather than hand-write (`Cost`,
  `Usage`, the observe wire types). Companions that lean on serde attributes
  (`skip_serializing_if`, internally tagged enums) hit the same boundaries the
  core did: tagged unions have no stdlib derive
  (`plans/parity/reference/porting-gotchas.md`).
- **Fixtures are not code.** 261 MB of cassettes and 90 MB of cassette tests
  must never be vendored; a wave that "ports" them ships a second repository's
  worth of data into this one. The port's own corpus is the precedent.
- **Async/tokio shapes.** `rig-agent` and `rig-cassette` are tokio-shaped
  (channels, `JoinHandle`s, cancellation). The port's answer is fibers and
  scoped `ensure` blocks (documented in the serve/writer cells). A companion
  port that carries `tokio::spawn` semantics literally will not compile and
  should not try.
- **The compiler's codegen bug shapes the runtime surface.** Virtual dispatch
  over a generic stream from inside one of its own implementers crashes
  Crystal 1.22.3 (`BUG: … has no type`); the port's answer is a proc box
  (`Streaming::RelayStream`). Companions that re-introduce a recursive
  `Iterator(T)` implementer will hit it again — read
  `plans/parity/reference/porting-gotchas.md` before writing one.
- **Wasm.** `WasmCompatSend`/`WasmCompatSync`/`wasm_compat` exist for upstream's
  wasm builds. The port states them as no-ops; a companion that depends on them
  for real wasm behavior has no Crystal target.

## Recording the decisions

Phase 15 closes when every crate in the inventory has one of: a ported
namespace with ledger rows and cells, a shard named with its repository, or an
exclusion with `upstream path / stand-in file / spec that must stay green`.
Write them into `plans/v44.md` Phase 15 in the same commit as the evidence, and
keep this file as the reasoning, not the state.

**State (2026-12-10, 15A):** that table now exists in
[v44.md](v44.md#the-decision-record-15a-2026-12-10) — 28 `crates/` rows plus the
three dev-only ones, one disposition each. This file's data was re-derived
against the pin in that commit; three port-side figures and one disposition
(`rig-vectorize`) were corrected here and in the table.
