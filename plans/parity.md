# crig Parity Roadmap

Read this file at the start of a session. Execute a whole feature chunk, including
its consumers, original tests and retirement. Historical slices are evidence;
small test batches are checkpoints within a feature, not separate work stages.

## Where we are

- **Last landed:** feature 8K — xAI's option mapping (2026-12-05): the catalog
  levels (no `minimal`/`max`, `none` where it can disable reasoning), automatic
  caching, the two service tiers, and `stop` refused on a reasoning Grok, on both
  routes. 8J landed Azure's, the ChatGPT backend's and Copilot's contracts; 8I
  OpenAI's own mapping; 8H the body checks; 8G closed the typed Responses API; 8F
  retired the typed WebSocket parser; 8E stored Copilot's wire; 8D ported the Chat
  corpus; 8C retired the typed Chat carrier; 8B/8A landed the shared vocabulary
  and the family's config/auth/modality/route surface.
- **Current focus:** Phase 8 — checklist, corpus, Copilot storage, both
  stream/Responses items, the body checks, OpenAI's own mapping and every family
  contract are closed; the fifteen provider dialects' mappings, the auth collapse,
  `llamacpp` and the agent adoption remain.
- **Next up:** **8L — the provider dialects' mappings** ([v44.md Phase
  8](v44.md#phase-8--openai-family)): `openrouter` (Chat and Responses),
  `deepseek`, `mistral`, `groq`, `together`, `venice`, `moonshot`, `zai`,
  `llamacpp`, `ollama`, `cohere`, `perplexity`, `minimax`, `xiaomimimo` and
  `mira`, which belong to their own provider phases (9–11).
- **Phase status:** Phases 0–7 are complete with their registered deferrals;
  Phase 8's checklist is complete and its per-dialect mapping and checklist
  deferrals remain; Phases 9–16 wait.
- **Pin:** `vendor/rig`, rig-core **v0.44.0**, `2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`.
- **Inventory:** 4,066 rows — 3,663 ported / 167 divergences / 236 missing; triage
  232. Manifests: 2,688 API items, 1,378 tests. A `missing` row can lag the code.
- **v0.43:** complete and released as `0.43.0`; do not reopen it.

### Plan files (status, and what is being worked on)

| File | Status / read when |
| --- | --- |
| [v44.md — Phase 6](v44.md#phase-6--history-replay-native-provenance-and-citations) | **complete** — checklist closed by 6A–6D; read its registered deferrals before touching a Phase 8/9 area |
| [Core storage and Phase 6 signoff](parity/next/core-storage-phase6-signoff.md) | **complete** — 6C.1, 6C.2 and 6D evidence plus the Phase 8/9/14/15 debt this phase handed on |
| [Phase 8: OpenAI family](parity/next/openai-family-phase8.md) | **in progress** — 8A–8K landed; the provider dialects' mappings and the checklist deferrals remain |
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

**Active checkpoint — 2026-12-05:** Phases 6 and 7 are complete and Phase 8 has
landed 8A–8K: surface reconciliation, the shared merge/finish vocabulary, the
typed Chat carrier retirement, the whole Chat wire corpus, Copilot's stored
configuration and wire, the typed WebSocket retirement, the typed Responses API
close-out, the catalog body checks and every family option mapping. The tree holds one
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

**Pick up next: 8L — the provider dialects' mappings** (see above). Full-width
provider JSON/Usage and strict media replies remain Phase 9; nested effect
history Phase 14; missing SDKs Phase 15; both Gemini `usage_of` rows stay
missing.

All four gates and the no-codegen build pass: 794 lint files, 4,066 inventory
rows (3,663 ported / 167 divergences / 236 missing; ceiling 232). Keep the cache
off the repo volume (`CRYSTAL_CACHE_DIR` under a temp directory); see
[Environment](parity/reference/environment.md).

### Work size and execution rule

An ordinary `continue` completes the next **whole feature chunk**: implementation,
actual consumers, exact upstream tests, obsolete-path retirement, parity updates
and gates, committed atomically. Do not stop at one helper, a few tests, a ledger
cleanup or one half of a provider round trip. Use those as checkpoints and keep
working. Split only at an independently usable capability or a real dependency
boundary, with the remaining scope and exit criteria recorded. Interrupted work
resumes inside the same feature. See [the chunk plan](parity/feature-chunks.md).

### Next up (feature chunks, in order)

| Chunk | Complete capability / exit condition |
| --- | --- |
| **6A — Native completion streams and history** | **complete** — indexed public streams, feedback, folded runtime history, rollback/continuation and runtime guard |
| **6B — Remaining native provider round trips** | **complete through 6B.5** — Cohere, Ollama, Anthropic Messages and both Gemini protocols adopted with actual consumers, options, originals/corpus and affected retirement; global reader audit remains 6C |
| **6C — Canonical storage and Phase 6 signoff** | **complete** — core native serde/identities, obsolete issuer/metadata/positional paths and the typed Responses encoder retired, structured output/transcript/history helpers shared, both global adoption guards passing and the phase checklist closed |
| **7A — Public stream/transcript contract** | **complete** — writer-only `Part`, `Streaming.delivered`, the failed partial, `parse_partial_arguments` and the websocket conformance cells |
| **7B — Origin-taking bus writer** | **complete** — `Relayed::Origin`/fold origin, `Reply.written(origin)`, the indexed `StreamWriter` and `Turn#close_open`'s run closure |
| **7C — Slot writer retirement** | **complete** — the slot/pending writer, its `Wire::Out` doors and the v0.43-only `Pending`/`Seal`/`IfMalformed` types deleted; spec decoders on the indexed protocol |
| **7D — Agent stream item contracts** | **complete** — pinned item members with their JSON door, `PromptResponse`/`StreamedAssistantContent` wire forms, runner call/result/retry reporting and the non-exhaustive guards |
| **7E — Runtime envelope and malformed dispatch** | **complete** — the pinned `RUN_FORMAT` 2 envelope with raw-token dispatch, the invalid-call hook for malformed calls and the consecutive-malformed cap |
| **8A — OpenAI family surface reconciliation** | **complete** — auth/config/modality/route declarations triaged to their existing port, `[DONE]` quirk and gateway user agent confirmed |
| **8B — Shared Chat merge and finish vocabulary** | **complete** — the ten `dto` merge rules and the two compat finish cells pass; the compat module owns the shared vocabulary |
| **8C — Typed Chat carrier retirement** | **complete** — native `Chat::Body.build` in the wire, the typed carrier and its GPT-6 guard deleted, and the request corpus signed off |
| **8D — Chat wire corpus** | **complete** — the 12 `wire/chat/reported/tests.rs` cells and the 11 remaining `wire/chat/tests.rs` cells; the `[DONE]`-quirk builder landed and the v0.43 file-id refusal retired |
| **7–11 — Public stream/provider features** | Complete public stream/runtime contracts and whole provider-family options/API/storage/routes/corpus features; follow the detailed chunks rather than individual checklist leaves |
| **12–16 — Retrieval/runtime/release features** | Complete tool/media/error and retrieval pipelines, observation/serve/effect integration, companion contracts, then adversarial corpus/release signoff |

The [feature chunk plan](parity/feature-chunks.md) gives Phase 7–16 capability
boundaries. Keep distinct full UInt64 provider JSON/Usage work in Phase 9 and
nested effect-history work in Phase 14. Pending dependencies keep their owning
phase open; planning a larger chunk does not waive any assertion or source guard.

### Gate baseline

Last measured green: **794 lint files; 4,066 inventory rows**
(3,663 ported / 167 divergences / 236 missing; triage ceiling 232), with
`make test` green beside them.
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

Read [AGENTS.md](../AGENTS.md#re-pinning-upstream-a-new-release-tag) and the
[release-maintenance reference](parity/reference/release-maintenance.md).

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
   at most 200 lines / 16 KB.** Check `wc -l -c plans/parity.md` after updates;
   split detail into linked files (status marked, next feature named) before
   crossing either limit. Do not read all archives at resume time or append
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
