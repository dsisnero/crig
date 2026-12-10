# crig Parity Roadmap

Read this file at the start of a session. Execute a whole feature chunk,
including its consumers, original tests and retirement; small test batches are
checkpoints within a feature, not separate work stages.

## Where we are

- **Last landed:** **the decision contract, `rig-typesafeai` and the routed
  agent (2026-12-10):**
  the crate's typed-question vocabulary is provider-neutral under
  `src/crig/decision/` and its transport under `src/crig/providers/typesafeai/`
  with the new `Jev` client, joined by the one interface every decision API
  answers on (`Crig::Decision::Source#evaluate`) — the Jev service, any
  `Crig::Eval` metric (`EvalSource`), and a source as a metric (`SourceEval`).
  Agents choose models two ways: normal selection without a hook, and
  `Agent#model_routing(policy)` through `Crig::Routing` (15C's first slice — a
  deterministic chooser with a per-turn receipt, informed by Chronicle's
  router). Before it: 15A's decision record (which corrected
  `rig-typesafeai` — it was already ported, not excluded), Phase 15's
  recommendations, the spec-crash fix, and 14F–14A / 13D–8L.
- **Current focus:** Phase 15 — companion-crate scope: its record is
  [companion-scope-phase15.md](parity/next/companion-scope-phase15.md), the
  decisions are in [v44.md Phase 15](v44.md#phase-15--non-core-companion-crates-scope-decisions).
- **Next up:** **15B — `rig-cassette`'s contract**: a replayer beside the shipped
  `Recorder` interface (`src/crig/serve/recorder.cr`), the verify rules, the
  record/replay split without the ECS, no vendored fixtures (the port keeps
  `spec/cassettes/`), and `TYPED_OPTIONS` §13 as the crate's specification. 15C
  continues from the routed agent (`Crig::Routing`, landed): its remaining
  `rig-agent`/`rig-memory` surface. Then 15D (provider SDKs) and 15E (the
  vector-store template, the `rig-vectorize` gaps and the exclusions).
- **Phase status:** Phases 0–14 complete with their deferrals (Phase 9's routed
  consumers and the companion packaging live in Phase 15; #2693's satellite half
  lives in the shard repositories); Phase 15 in progress (15A landed, 15B next);
  Phase 16 waits.
- **Pin:** rig-core **v0.44.0** at `2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`
  (`vendor/rig`); v0.43 is complete and released as `0.43.0` — do not reopen it.

### Plan files (status, and what is being worked on)

| File | Status / read when |
| --- | --- |
| [v44.md — Phase 6](v44.md#phase-6--history-replay-native-provenance-and-citations) | **complete** — read its registered deferrals before touching a Phase 8/9 area |
| [Core storage and Phase 6 signoff](parity/next/core-storage-phase6-signoff.md) | **complete** — 6C.1, 6C.2 and 6D evidence plus the Phase 8/9/14/15 debt this phase handed on |
| [Phase 8: OpenAI family](parity/next/openai-family-phase8.md) | **complete** — 8A–8N landed and the typed provider-option/streaming cells closed in Phase 9 (9D/9E) |
| [Phase 7: stream/transcript contract](parity/next/stream-transcript-phase7.md) | **complete** — 7A–7E: stream/transcript contract, bus writer, slot retirement, agent items, runtime envelope + malformed dispatch |
| [Gemini Interactions record](parity/next/gemini-interactions-round-trip.md) | **complete** — feature 6B.5, new/stored/resumed native public consumers, originals/corpus and typed retirement |
| [Gemini GenerateContent record](parity/next/gemini-public-generate-content-round-trip.md) | **complete** — feature 6B.4, native options/public/cache/recovery, originals/corpus and retirement |
| [Anthropic family record](parity/next/anthropic-public-messages-round-trip.md) | **complete** — feature 6B.3, public Messages/options/cache, originals/corpus and retirement |
| [Ollama](parity/next/ollama-native-round-trip.md), [Cohere](parity/next/cohere-native-round-trip.md) family records | **complete** — 6B.2/6B.1 evidence, retirement; numeric debt landed in Phase 9 |
| [Phase 14: observe/serve/effect](parity/next/observe-serve-effect-phase14.md) | **complete** — 14A–14F landed (the streaming rule, the observe/adapter adoption, the origin-first reply, the equivalence matrix, full-width effect history, the trace read-back) |
| [Phase 15: companion scope](parity/next/companion-scope-phase15.md) | **in progress** — 15A (the decision record) landed; 15B is next, then 15C–15E (the cassette contract, the agent/memory runtime, the provider SDKs, the vector-store cadence) |
| [Feature chunks](parity/feature-chunks.md) | **active execution plan** — capabilities and exit conditions for Phases 8–16 |
| [Companion-crate porting](companion_crate_porting.md) | **planning reference** — Phase 15's recommendations: the crate inventory, per-crate pros/cons, and the porting order |
| [v44-active.md](parity/v44-active.md) | **in progress** — current phase roll-up and exit conditions |
| [v44_phase_0_triage.md](v44_phase_0_triage.md) | re-base/triage landed; fixture extraction and surviving-corpus review belong to their consuming phases |
| [rust_port_inventory.tsv](inventory/rust_port_inventory.tsv) | current per-symbol status and source/spec evidence |
| [Environment](parity/reference/environment.md) | **maintained reference** — external-drive failures, caches, credentials and recovery |
| [Crystal porting gotchas](parity/reference/porting-gotchas.md) | **maintained reference** — consult for the language/toolchain behavior you encounter |
| [Release maintenance](parity/reference/release-maintenance.md) | **maintained reference** — only when re-pinning upstream or changing ledger structure |
| [Provider-switch procedure](parity/reference/provider-switch.md) | **v0.43 reference** — older provider migration procedure; verify against the current pin |
| [History index](parity/history/README.md) | **archived** — bounded snapshots of prior session/feature notes; read only for specific evidence |
| [v43-active.md](parity/v43-active.md), [v43.md](v43.md) | **complete** — closed v0.43 phase plan/checklist |
| [v42-historical.md](parity/v42-historical.md), [v41-and-earlier.md](parity/v41-and-earlier.md) | **complete** — older releases |

### Pick up here (next session)

**Active checkpoint — 2026-12-10:** Phases 6–14 are complete; both global guards
pass with empty pending lists. Per-phase evidence in
[Phase 8](parity/next/openai-family-phase8.md),
[Phase 7](parity/next/stream-transcript-phase7.md),
[Phase 6](parity/next/core-storage-phase6-signoff.md),
[Phase 14](parity/next/observe-serve-effect-phase14.md) and the Phase 9–13
records in [v44-active.md](parity/v44-active.md).

**API direction:** follow the pinned vendor API. Migrate callers and retire old
interfaces in the same feature; retention notes describe debt. Preserve unrelated
`.env.enc.json` and `shard.lock`; never stage either. See
[AGENTS.md](../AGENTS.md#public-api-direction).

**Pick up next: 15B, `rig-cassette`'s contract.** Read
[the Phase 15 record](parity/next/companion-scope-phase15.md) first: its 15B
section names the deliverable (a replayer beside the shipped `Recorder`
interface, the verify rules, the record/replay split without the ECS, no
vendored fixtures) and the specs to keep green. The decisions 15B builds on are
the [15A table](v44.md#the-decision-record-15a-2026-12-10); the reasoning is in
[companion_crate_porting.md](companion_crate_porting.md). The 94 `missing`
ledger rows are **Phase 16's** reconciliation, not this phase's work.

The landed slices read as [the decision
contract](v44.md#the-decision-contract-and-rig-typesafeai-landed-2026-12-10) and
[the chooser](v44.md#the-deterministic-model-chooser-landed-2026-12-10-15cs-first-slice).

All four gates and the no-codegen build pass: 794 lint files, 5,603 examples,
4,066 inventory rows (3,809 ported / 163 divergences / 94 missing; triage
ceiling 93).
Keep the cache
off the repo volume (`CRYSTAL_CACHE_DIR` under a temp directory); see
[Environment](parity/reference/environment.md).

### Work size and execution rule

An ordinary `continue` completes the next **whole feature chunk**: implementation,
actual consumers, exact upstream tests, obsolete-path retirement, parity updates
and gates, committed atomically. Do not stop at a helper, a few tests, a ledger
cleanup or half a provider round trip; use those as checkpoints and keep working.
Split only at an independently usable capability or a real dependency boundary,
with the remaining scope and exit criteria recorded. Interrupted work resumes
inside the same feature. See [the chunk plan](parity/feature-chunks.md).

### Next up (feature chunks, in order)

| Chunk | Complete capability / exit condition |
| --- | --- |
| **6A–7E — Phases 6 and 7** | **complete** — canonical storage and both provider round-trip phases, the stream/transcript contract, the origin-taking bus writer, slot retirement, agent item contracts and the run envelope; evidence in their records |
| **8A–8M — Phase 8's checklist** | **complete** — surface reconciliation, merge/finish vocabulary, typed Chat carrier retired, the whole Chat corpus, Copilot's stored wire, the typed WebSocket parser retired, the typed Responses API closed, the catalog body checks, the OpenAI/Azure/ChatGPT/Copilot/xAI option mappings, four dialect tables and the shared auth |
| **8L — every dialect table** | **complete** — OpenRouter (Chat + Responses), Mistral, Groq, Together, Venice, Moonshot, Z.AI, Perplexity, MiniMax beside the earlier four; Cohere and Ollama keep their native mappers |
| **8N — the agent's `Item(StreamEvent)` adoption** | **complete** — the driver and assembler speak `Item(StreamEvent)`, `StreamAssistantItem` carries it, and `src/crig/streaming.cr`'s v0.43 accumulator is gone; evidence in the Phase 8 record |
| **9–11 — provider families** | **Phases 9–11 complete** — the numeric boundary (9A), the media reply readers (9B), the typed-document retirement (9C), the typed provider-option/streaming cells (9D/9E), the non-chat embeddings/model-listing reconciliation (10A), Together's mirror-surface retirement (11A), the remaining provider surfaces (11B), the Chat compatibility-seam retirement (11C) and the embedding-reply plumbing plus dependency guard (11D) landed |
| **12–16 — retrieval/runtime/release** | **Phases 12–14 complete; Phase 15 in progress (15A landed, 15B next)** — 12A–12E landed (the tool family and media suites); 13A the named vector-search results, the typestate request, the relaxed payload bounds and `SqlCondition`'s placeholders; 13B one embedding reply plus the embeddings/loaders/listing verification; 13C the Cohere image adapter; 13D the text `EmbeddingModel` adapters retired onto `driver::Model`; 14A the telemetry streaming rule (#2724); 14B the observe/adapter adoption (request secrets + the reply-header allowlist); 14C the streamed reply's origin-first rule (`Observe#origin`/`Recorder#origin` required); 14D the 35-case equivalence matrix and the opaque/reasoning content projections; 14E full-width stored effect history (the Phase 6 deferral); 14F the observation trace's full-width read-back, **closing Phase 14**; 15A the companion-crate decision record (the [table](v44.md#the-decision-record-15a-2026-12-10): every crate one disposition, correcting `rig-vectorize` to an in-tree partial with its four gaps in 15E); next 15B `rig-cassette`'s contract (15C–15E behind it), then Phase 16 release signoff |

The [feature chunk plan](parity/feature-chunks.md) gives Phase 7–16 capability
boundaries. Keep distinct full UInt64 provider JSON/Usage work in Phase 9 and
nested effect-history work in Phase 14. Pending dependencies keep their owning
phase open; planning a larger chunk does not waive any assertion or source guard.

### Gate baseline

Last measured green: **794 lint files; 5,603 examples; 4,066 inventory rows**
(3,809 ported / 163 divergences / 94 missing; triage ceiling 93).
Run all four gates before editing, with the cache off the external repo volume:

```bash
make format
CRYSTAL_CACHE_DIR=/private/tmp/crig-gate-cache make lint test
make inventory
```

Tests need localhost sockets for mock HTTP servers, but no credentials. Never
run concurrent compiles in the same cache. An IO error or vanished working
directory can be the external volume; read **Environment** before treating it
as a red test. Before committing, also run
`CRYSTAL_CACHE_DIR=/private/tmp/crig-gate-cache crystal build src/crig.cr --no-codegen`.

### Environment

Keep `CRYSTAL_CACHE_DIR` off `/Volumes/extreme_ssd`. For drive/cache failures,
probe-cache recovery and credential rules, read the
[environment reference](parity/reference/environment.md).

### Crystal porting gotchas (learned the hard way; do not rediscover)

Read the [topic reference](parity/reference/porting-gotchas.md) only when the
current code or a compiler failure calls for it.

### Re-pinning upstream (the procedure and what has bitten us)

Read [AGENTS.md](../AGENTS.md#re-pinning-upstream-a-new-release-tag) and the [release-maintenance reference](parity/reference/release-maintenance.md).

### Last landed

`git log --oneline` is the history. The live feature is named in **Pick up here**
and in [the Phase 14 record](parity/next/observe-serve-effect-phase14.md).

## Session continuity

1. Read **Where we are**, **Pick up here**, and **Gate baseline**. Open the
   current phase's record (Phase 14 today) and its checklist/deferrals in
   `v44.md`; follow other links as needed.
2. Check `git status` and `git log --oneline -10`. Preserve unrelated
   `.env.enc.json` and `shard.lock` changes; never stage them.
3. Sweep the feature with `chiasmus_search`, read the hits and the ledger's
   source/spec refs, then run the four gates. If semantic search is unavailable,
   use `rg` plus all named refs and record the name-based sweep in the commit.
4. Complete the whole next feature chunk; small test batches are checkpoints.
   Port tests red before green; preserve the pinned behavior. Run the four gates,
   update inventory and all three live plans, register any deferred behavior in
   its owning phase with source/stand-in/spec refs, and commit one atomic feature.
5. Keep this file to the live state, next feature, gate counts and links. **Target
   at most 200 lines / 16 KB** (`wc -l -c plans/parity.md` after updates); split
   detail into linked files (status marked, next feature named) before crossing
   either limit. Do not read all archives at resume time or append
   completed-feature narratives back into this file.

The full workflow and definition of done live in [AGENTS.md](../AGENTS.md) and
[docs/resuming.md](../docs/resuming.md).

## Upstream Baseline

[0xPlaygrounds/rig](https://github.com/0xPlaygrounds/rig), rig-core v0.44.0 at
`2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`. The prior v0.43 baseline and companion
crate history are archived; the vendor pin is the contract for current work.

## Remaining Gaps

The [ledger](inventory/rust_port_inventory.tsv) owns per-symbol gaps;
[v44.md](v44.md) owns work items/deferrals. Phase 16 must rerun the upstream
adversarial gate against this pin before release. See the live phase roll-up
for exit conditions; archived counts and queues are historical only.
