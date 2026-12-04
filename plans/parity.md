# crig Parity Roadmap

Read this file at the start of a session. Execute a whole feature chunk, including
its consumers, original tests and retirement. Historical slices are evidence;
small test batches are checkpoints within a feature, not separate work stages.

## Where we are

- **Last landed:** feature 7D — agent stream item contracts (2026-12-04).
  `Crig::MultiTurnStreamItem` carries the pinned member set with its JSON door
  (`type` tag, camelCase members, nested payloads), the runner reports committed
  calls/results/retries, `PromptResponse` and `StreamedAssistantContent` gained
  their wire forms, and a guard spec walks the four `#[non_exhaustive]` agent
  types. 7A (public stream/transcript contract), 7B (origin-taking bus writer)
  and 7C (legacy slot writer retirement) landed the same day.
- **Current focus:** Phase 7 — stream/transcript. What remains is the persisted
  runtime envelopes and the malformed-dispatch hook policy (7E), the last
  Phase 7 chunk.
- **Next up:** **7E — persisted runtime envelopes.** Follow
  [the Phase 7 record](parity/next/stream-transcript-phase7.md).
- **Phase status:** Phases 0–6 are complete with their registered deferrals;
  Phase 7 is in progress (7A–7D landed). Fixture extraction belongs to the
  phase needing each fixture. The detailed phase roll-up is linked below.
- **Pin:** `vendor/rig`, rig-core **v0.44.0**,
  `2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`.
- **Inventory:** 4,066 rows — 3,577 ported / 167 intentional divergences /
  322 missing; triage ceiling 317. Generated manifests: 2,688 API items and
  1,378 tests. Missing rows can lag implementation; read their source/spec refs.
- **v0.43:** complete and released as `0.43.0`; do not reopen its phases.

### Plan files (status, and what is being worked on)

| File | Status / read when |
| --- | --- |
| [v44.md — Phase 6](v44.md#phase-6--history-replay-native-provenance-and-citations) | **complete** — checklist closed by 6A–6D; read its registered deferrals before touching a Phase 8/9 area |
| [Core storage and Phase 6 signoff](parity/next/core-storage-phase6-signoff.md) | **complete** — 6C.1, 6C.2 and 6D evidence plus the Phase 8/9/14/15 debt this phase handed on |
| [Phase 7: stream/transcript contract](parity/next/stream-transcript-phase7.md) | **in progress** — 7A–7D landed; the runtime envelopes remain |
| [Gemini Interactions record](parity/next/gemini-interactions-round-trip.md) | **complete** — feature 6B.5, new/stored/resumed native public consumers, originals/corpus and typed retirement |
| [Gemini GenerateContent record](parity/next/gemini-public-generate-content-round-trip.md) | **complete** — feature 6B.4, native options/public/cache/recovery, originals/corpus and retirement |
| [Anthropic family record](parity/next/anthropic-public-messages-round-trip.md) | **complete** — feature 6B.3, public Messages/options/cache, originals/corpus and retirement |
| [Ollama family record](parity/next/ollama-native-round-trip.md) | **complete** — feature 6B.2 evidence, retirement and registered numeric debt |
| [Cohere family record](parity/next/cohere-native-round-trip.md) | **complete** — feature 6B.1 evidence, retirement and registered numeric debt |
| [Feature chunks](parity/feature-chunks.md) | **active execution plan** — substantial capabilities and exit conditions for remaining Phases 6–16 |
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

**Active checkpoint — 2026-12-04:** Phase 6 is complete and Phase 7 has landed
7A–7D: one `CallId` identity everywhere, canonical reasoning storage,
the native Responses socket fold, no message-id axis, one structured-output
policy (`Crig::StructuredOutput`), a writer-only `Streaming::Part`, the
`Streaming.delivered`/`parse_partial_arguments` doors, a fold-owned bus writer
that carries the reply's origin, one indexed writer protocol with the legacy
slot API retired, and the agent stream's pinned item vocabulary with its JSON
door and non-exhaustive guards. Both global guards pass with an empty
pending list. Read
[the Phase 7 record](parity/next/stream-transcript-phase7.md) for 7A's evidence
and what follows, and
[the Phase 6 record](parity/next/core-storage-phase6-signoff.md) for the
registered Phase 8/9 debt.

**History — 2026-12-03:** feature 6B.5 landed native Interactions
new/stored/resumed HTTP, indexed history/options, real agent feedback, exact
originals/corpus and the typed reader retirement. Preserve unrelated
`.env.enc.json` and `shard.lock`; never stage either.

**API direction:** follow the pinned vendor API. Migrate callers and retire old
interfaces in the same feature; compatibility-retention notes describe debt.
See [AGENTS.md](../AGENTS.md#public-api-direction).

**Pick up next: 7E — the persisted runtime envelopes and malformed dispatch.**
Follow [the Phase 7 record](parity/next/stream-transcript-phase7.md): the full
persisted run state/schema with raw-token dispatch and full-width nested message
offsets, then the pinned malformed-dispatch hook policy. Full-width provider JSON/Usage and independent strict media
replies remain Phase 9; nested effect history remains Phase 14; missing SDKs
remain Phase 15. Both Gemini usage_of rows stay missing for the numeric boundary.

All four gates and the no-codegen build pass: 790 lint files, 5,428 examples,
4,066 inventory rows (3,577 ported / 167 divergences / 322 missing; ceiling
317). Keep the compiler cache off the repo volume (`CRYSTAL_CACHE_DIR` under a
temp directory); see [Environment](parity/reference/environment.md).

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
| **7–11 — Public stream/provider features** | Complete public stream/runtime contracts and whole provider-family options/API/storage/routes/corpus features; follow the detailed chunks rather than individual checklist leaves |
| **12–16 — Retrieval/runtime/release features** | Complete tool/media/error and retrieval pipelines, observation/serve/effect integration, companion contracts, then adversarial corpus/release signoff |

The [feature chunk plan](parity/feature-chunks.md) gives Phase 7–16 capability
boundaries. Keep distinct full UInt64 provider JSON/Usage work in Phase 9 and
nested effect-history work in Phase 14. Pending dependencies keep their owning
phase open; planning a larger chunk does not waive any assertion or source guard.

### Gate baseline

Last measured green: **790 lint files; 5,411 examples; 4,066 inventory rows**.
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

### Last landed (recent; the full history is `git log --oneline`)

Codex Responses landed in slice 26; Azure Responses in slice 25.
Copilot Responses/public-driver adoption landed in slice 24; OpenAI Responses
started the queue in slice 21.
Completed-slice evidence is in Phase 6 of [v44.md](v44.md); older evidence is in
the [history index](parity/history/README.md).

## Session continuity

1. Read **Where we are**, **Pick up here**, and **Gate baseline**. Open the
   current Phase 6 checklist/deferrals in `v44.md`; follow other links as needed.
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
   split detailed history/reference material before crossing either limit.
   Link each split file (directly or through a topic index), mark its status,
   and identify the file/feature being worked on next. Do not read all archives
   at resume time or append completed-feature narratives back into this file.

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
