# crig Parity Roadmap

Read this file at the start of a session. Follow only the links needed for the
current feature; historical notes are not part of the resume checklist.

## Where we are

- **Last landed:** Gemini GenerateContent native history target and request
  encoding (2026-11-30, Phase 6 slice 35).
- **Current focus:** Phase 6 — history replay, native provenance and citations.
  The named Chat/Responses/Messages adopters, their native decoders and canonical
  citations have landed. Gemini REST GenerateContent now uses shared preparation
  and native encoding; legacy exceptions remain registered in the detailed plan.
- **Next up:** Gemini GenerateContent indexed native decoder and original replay
  cells; remaining native decoders, stream retirement and adoption guards follow.
- **Phase status:** Phases 0–5 are complete with their registered deferrals;
  Phase 6 is in progress; Phases 7–16 wait. Fixture extraction belongs to the
  phase needing each fixture. The detailed phase roll-up is linked below.
- **Pin:** `vendor/rig`, rig-core **v0.44.0**,
  `2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`.
- **Inventory:** 4,066 rows — 3,340 ported / 168 intentional divergences /
  558 missing; triage ceiling 530. Generated manifests: 2,688 API items and
  1,378 tests. Missing rows can lag implementation; read their source/spec refs.
- **v0.43:** complete and released as `0.43.0`; do not reopen its phases.

### Plan files (status, and what is being worked on)

| File | Status / read when |
| --- | --- |
| [v44.md — Phase 6](v44.md#phase-6--history-replay-native-provenance-and-citations) | **in progress** — feature checklist and registered deferrals; read the Phase 6 item being worked on |
| [Next: Gemini native decoding](parity/next/gemini-native-decoder.md) | **not started** — replace typed/slot decoding and port original replay cells |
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

**Checkpoint — 2026-11-30:** Phase 6 slice 35 is complete and verified; no gate process is running.
The configured
GenerateContent wire now names a native ReplayTarget and uses native parts/body
encoding through FinalBody; its typed/issuer builder is no longer on that path.
Preserve unrelated `.env.enc.json` and `shard.lock`; never stage either.

**API direction:** follow the pinned vendor API. Migrate callers and remove old
interfaces; historical compatibility-retention entries are debt to retire, not
requirements to preserve. See [AGENTS.md](../AGENTS.md#public-api-direction).

**Last landed — Phase 6 slice 35: Gemini native target/encoding.**
Native items, canonical fallback, model-dependent IDs, signatures, media,
system/document placement, cached declarations and final raw precedence pass
24 new request cases, including both real driver modes. One new extension case
pins safety settings replacing the base null; caching uses prepared turn boundaries.
Both modes report GenerateContent telemetry. Nineteen exact inventory rows drain.
Public typed consumers/Interactions remain registered in Phase 9; external
Vertex/gRPC scope is owned by Phase 15;
native decoding and global adoption guards are still owed.

**Pick up next: Gemini GenerateContent indexed native decoder.**
Follow [the bounded handoff](parity/next/gemini-native-decoder.md). Replace the
configured typed/slot/issuer reader through indexed Out; sign off original decode
and replay cells only with actual configured driver evidence. The separate
effect-memory UInt64 reader gap stays in Phase 14. Phases 7–14 wait.

Four gates pass: 699 lint files, 5,273 examples and 4,066 inventory rows.
No-codegen build is green. Log `/private/tmp/crig-gemini-gates-final.log`;
cache `/private/tmp/crig-gate-cache`. Inventory: 3,340 ported / 168 divergences /
558 missing; ceiling 530.

### Next up (ordered candidates)

1. Gemini GenerateContent indexed native decoding and original replay cells;
   retain native encoding, other history families and document/capture parity.
2. Other native decoders, original writer sequences and source adoption guards.
   Retire legacy stream/typed readers with actual consumers; synthetic native
   attachments do not sign off original decoder or runtime history tests.
3. Phases 7–14 consume the shared substrate and wire the remaining provider
   options. Phases 15–16 close non-core scope, corpus reconciliation and release.

### Gate baseline

Last measured green: **699 lint files; 5,273 examples; 4,066 inventory rows**.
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
4. Port tests red before green; preserve the pinned behavior. Run the four gates,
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
