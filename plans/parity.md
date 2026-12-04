# crig Parity Roadmap

Read this file at the start of a session. Execute a whole feature chunk, including
its consumers, original tests and retirement. Historical slices are evidence;
small test batches are checkpoints within a feature, not separate work stages.

## Where we are

- **Last landed:** feature 6C.2 — native Responses socket turns and the
  message-id axis (2026-12-04). 6C.1 had already landed canonical identity and
  reasoning storage (tagged `CallId` with its consumers, `Reasoning` as
  text/redaction/provider item, `ReasoningContent`/`Issuer`/`SealedReasoning`
  and the dead typed converters retired, the provider-replay guard). 6C.2 moved
  the websocket session onto the native `ResponsesBody`/`decode_terminal_response`
  fold, deleted the typed Responses request encoder with its remaining cells, and
  retired `message_id` from `ResponseIdentity`/`Finish`/`CompletionResponse`/
  `StreamFinal`/`Streamed` and the agent/runner/serve consumers — the reply's
  origin is the one place a turn says where it came from.
- **Current focus:** Phase 6 signoff. Core storage, identities and both global
  adoption guards are complete; the typed Chat wire vehicle (Phase 8) and the
  full-width Usage/document readers (Phase 9) remain registered in their phases.
- **Next up:** **Phase 6 signoff audit** — re-read every Phase 6 ledger row and
  registered deferral, close the ones this feature satisfied, keep the registered
  Phase 8/9/14/15 debt listed, then activate Phase 7 (public streams and provider
  features).
- **Phase status:** Phases 0–5 are complete with their registered deferrals;
  Phase 6 is in progress; Phases 7–16 wait. Fixture extraction belongs to the
  phase needing each fixture. The detailed phase roll-up is linked below.
- **Pin:** `vendor/rig`, rig-core **v0.44.0**,
  `2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`.
- **Inventory:** 4,066 rows — 3,551 ported / 167 intentional divergences /
  348 missing; triage ceiling 342. Generated manifests: 2,688 API items and
  1,378 tests. Missing rows can lag implementation; read their source/spec refs.
- **v0.43:** complete and released as `0.43.0`; do not reopen its phases.

### Plan files (status, and what is being worked on)

| File | Status / read when |
| --- | --- |
| [v44.md — Phase 6](v44.md#phase-6--history-replay-native-provenance-and-citations) | **in progress** — feature checklist and registered deferrals; read the Phase 6 item being worked on |
| [Next: Core storage and Phase 6 signoff](parity/next/core-storage-phase6-signoff.md) | **in progress** — 6C.1 and 6C.2 landed; the signoff audit and the registered Phase 8/9 debt remain |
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

**Active checkpoint — 2026-12-04:** 6C.1 and 6C.2 are complete and committed.
The tree holds one call identity (`CallId` provider/local) everywhere, reasoning
stores text/redaction with its provider item, the retired
`ReasoningContent`/`Issuer`/`SealedReasoning`/`Thoughts`/typed converters are
gone, the websocket session drives the native `ResponsesBody` and folds its
terminal document through the wire, and no core identity carries a message id
(`Origin.response_id` is the one provenance). Both global guards pass with an
empty pending list: `spec/crig/provider_replay_adoption_spec.cr` and
`spec/crig/runtime_fold_adoption_spec.cr`. Read
[the 6C handoff](parity/next/core-storage-phase6-signoff.md) for the signoff
audit and the registered Phase 8/9 debt.

**History — 2026-12-03:** feature 6B.5 landed native Interactions
new/stored/resumed HTTP, indexed history/options, real agent feedback, exact
originals/corpus and the typed reader retirement. Preserve unrelated
`.env.enc.json` and `shard.lock`; never stage either.

**API direction:** follow the pinned vendor API. Migrate callers and retire old
interfaces in the same feature; compatibility-retention notes describe debt.
See [AGENTS.md](../AGENTS.md#public-api-direction).

**Pick up next: Phase 6 signoff audit.**
Follow [the complete handoff](parity/next/core-storage-phase6-signoff.md).
Audit the actual core storage and provider readers against the pin, complete
native message/response serde and identities, retire the remaining old paths
with their callers and pass the provider-reader and runtime-fold guards.
Older Phase 6 deferrals can name paths already retired by 6B; sweep before
planning. Full-width provider JSON/Usage and independent strict media replies
remain Phase 9; nested effect history remains Phase 14; missing SDKs remain
Phase 15. Both Gemini usage_of rows stay missing for the numeric boundary.

All four gates and the no-codegen build pass: 790 lint files, 5,411 examples,
4,066 inventory rows (3,551 ported / 167 divergences / 348 missing; ceiling
342). System-disk exhaustion keeps the compiler cache on an off-volume RAM disk
with debug symbols disabled; every test and probe ran unchanged, and the RAM
volume is detached after the gates.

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
| **6C — Canonical storage and Phase 6 signoff** | Core native message/response serde and identities finished, obsolete issuer/metadata/positional paths retired, remaining Phase 6 debt reconciled and both global adoption guards passing |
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
