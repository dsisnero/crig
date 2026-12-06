# crig Parity Roadmap

Read this file at the start of a session. Execute a whole feature chunk, including
its consumers, original tests and retirement. Historical slices are evidence;
small test batches are checkpoints within a feature, not separate work stages.

## Where we are

- **Last landed:** `8133cb2` — four provider dialects' option tables (llama.cpp,
  DeepSeek, MiMo, Mira), after 8M's shared auth collapse and the native-auth
  record cells. **Phase 8's checklist is closed**: 8A surface, 8B merge/finish
  vocabulary, 8C typed Chat carrier, 8D Chat corpus, 8E Copilot storage, 8F
  WebSocket parser, 8G typed Responses API, 8H body checks, 8I–8K option mapping
  (OpenAI, Azure/ChatGPT/Copilot, xAI), 8L four dialects, 8M auth.
- **Current focus:** the two remaining Phase 8 registrations — the agent's
  `Item(StreamEvent)` adoption, and the ten provider dialects' option tables.
- **Next up:** **the agent's `Item(StreamEvent)` adoption** (registered by 8F; see
  [the Phase 8 record](parity/next/openai-family-phase8.md#8f--the-legacy-model-stream-api-and-the-websocket-parser-complete)):
  `StreamedTurnDriver`/`StreamedTurnAssembler` (`src/crig/agent/run/streamed_driver.cr`,
  `.../streamed_turn_assembler.cr`, `.../streamed.cr`) still ingest
  `StreamedAssistantContent`; retiring `Crig::StreamingCompletionResponse`,
  `RawStreamingChoice` and `StreamedAssistantContent` from `src/crig/streaming.cr`
  touches 26 spec files plus `spec/support/{test_models,runner_helpers}.cr`. Keep
  `spec/crig/streaming_spec.cr`, `spec/crig/streaming/canonical_model_spec.cr`,
  `spec/crig/agent/streamed_delta_dispatch_spec.cr` and the agent suites green
  through the move.
- **Then:** **8L's remaining ten dialects** — `openrouter` (Chat and its Responses
  contract), `mistral`, `groq`, `together`, `venice`, `moonshot`, `zai`, `cohere`,
  `perplexity`, `minimax`. They belong to phases 9–11; for each, sweep its own
  wire for an existing native mapper first (Ollama and Cohere have one).
- **Phase status:** Phases 0–7 complete with their registered deferrals; Phase 8's
  checklist closed with those two registrations; Phases 9–16 wait.
- **Pin:** `vendor/rig`, rig-core **v0.44.0**, `2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`.
- **Inventory:** 4,066 rows — 3,665 ported / 167 divergences / 234 missing; triage
  230. Manifests: 2,688 API items, 1,378 tests. A `missing` row can lag the code.
- **v0.43:** complete and released as `0.43.0`; do not reopen it.

### Plan files (status, and what is being worked on)

| File | Status / read when |
| --- | --- |
| [v44.md — Phase 6](v44.md#phase-6--history-replay-native-provenance-and-citations) | **complete** — checklist closed by 6A–6D; read its registered deferrals before touching a Phase 8/9 area |
| [Core storage and Phase 6 signoff](parity/next/core-storage-phase6-signoff.md) | **complete** — 6C.1, 6C.2 and 6D evidence plus the Phase 8/9/14/15 debt this phase handed on |
| [Phase 8: OpenAI family](parity/next/openai-family-phase8.md) | **in progress (checklist closed)** — 8A–8M landed; the agent item adoption and ten dialect tables remain |
| [Phase 7: stream/transcript contract](parity/next/stream-transcript-phase7.md) | **complete** — 7A–7E: stream/transcript contract, bus writer, slot retirement, agent items, runtime envelope + malformed dispatch |
| [Gemini Interactions record](parity/next/gemini-interactions-round-trip.md) | **complete** — feature 6B.5, new/stored/resumed native public consumers, originals/corpus and typed retirement |
| [Gemini GenerateContent record](parity/next/gemini-public-generate-content-round-trip.md) | **complete** — feature 6B.4, native options/public/cache/recovery, originals/corpus and retirement |
| [Anthropic family record](parity/next/anthropic-public-messages-round-trip.md) | **complete** — feature 6B.3, public Messages/options/cache, originals/corpus and retirement |
| [Ollama family record](parity/next/ollama-native-round-trip.md) | **complete** — feature 6B.2 evidence, retirement and registered numeric debt |
| [Cohere family record](parity/next/cohere-native-round-trip.md) | **complete** — feature 6B.1 evidence, retirement and registered numeric debt |
| [Feature chunks](parity/feature-chunks.md) | **active execution plan** — capabilities and exit conditions for Phases 8–16 |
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

**Active checkpoint — 2026-12-05:** Phases 6 and 7 are complete and Phase 8's
checklist has landed 8A–8M: surface reconciliation, the shared merge/finish
vocabulary, the typed Chat carrier retirement, the whole Chat wire corpus,
Copilot's stored configuration and wire, the typed WebSocket retirement, the typed
Responses API close-out, the catalog body checks, the OpenAI/Azure/ChatGPT/
Copilot/xAI option mappings, four more dialect tables and one shared OAuth
vocabulary (with the native-auth record cells). The tree holds one
`CallId` identity, canonical reasoning storage, the native Responses socket fold,
one structured-output policy, a writer-only `Streaming::Part`, a fold-owned bus
writer, one indexed writer protocol, the agent stream's pinned item vocabulary and
JSON door, the pinned run envelope and the malformed-call policy, the Chat wire's
native body builder and its citation/cost corpus, a Copilot wire stored rather
than rebuilt, and one raw Responses classifier behind the HTTP stream, the
document and the socket; both global guards pass with empty pending lists. Read
[the Phase 8 record](parity/next/openai-family-phase8.md) first, then the
[Phase 7](parity/next/stream-transcript-phase7.md) and
[Phase 6](parity/next/core-storage-phase6-signoff.md) records.

**API direction:** follow the pinned vendor API. Migrate callers and retire old
interfaces in the same feature; retention notes describe debt. Preserve unrelated
`.env.enc.json` and `shard.lock`; never stage either. See
[AGENTS.md](../AGENTS.md#public-api-direction).

**Pick up next: the agent's `Item(StreamEvent)` adoption** (see above), then 8L's
ten dialect tables. Full-width provider JSON/Usage and strict media replies remain
Phase 9; nested effect history Phase 14; missing SDKs Phase 15; both Gemini
`usage_of` rows stay missing.

All four gates and the no-codegen build pass: 796 lint files, 5,515 examples,
4,066 inventory rows (3,665 ported / 167 divergences / 234 missing; ceiling 230).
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
| **8L (remaining) — ten dialect tables** | **next after the agent item** — `openrouter` (Chat + Responses), `mistral`, `groq`, `together`, `venice`, `moonshot`, `zai`, `cohere`, `perplexity`, `minimax`; phases 9–11 work, registered with their rows |
| **Agent item adoption** | **next** — `Item(StreamEvent)` through `StreamedTurnDriver`/`StreamedTurnAssembler`, retiring the legacy choice accumulator; exit when `spec/crig/streaming.cr`'s types are gone and the agent suites are green |
| **9–11 — provider families** | Complete each provider family's options/API/storage/routes/corpus features; follow the detailed chunks rather than individual checklist leaves |
| **12–16 — retrieval/runtime/release** | Complete tool/media/error and retrieval pipelines, observation/serve/effect integration, companion contracts, then adversarial corpus/release signoff |

The [feature chunk plan](parity/feature-chunks.md) gives Phase 7–16 capability
boundaries. Keep distinct full UInt64 provider JSON/Usage work in Phase 9 and
nested effect-history work in Phase 14. Pending dependencies keep their owning
phase open; planning a larger chunk does not waive any assertion or source guard.

### Gate baseline

Last measured green: **796 lint files; 5,515 examples; 4,066 inventory rows**
(3,665 ported / 167 divergences / 234 missing; triage ceiling 230).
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
and in [the Phase 8 record](parity/next/openai-family-phase8.md).

## Session continuity

1. Read **Where we are**, **Pick up here**, and **Gate baseline**. Open the
   current phase's record (Phase 8 today) and its checklist/deferrals in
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
