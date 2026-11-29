# crig Parity Roadmap

Read this file at the start of a session. Follow only the links needed for the
current feature; historical notes are not part of the resume checklist.

## Where we are

- **Last landed:** DeepSeek Chat replay-target adoption
  (2026-11-29, Phase 6 slice 12).
- **Current focus:** Phase 6 — history replay, native provenance and citations.
  Native values/lifecycle, shared history adaptation, completion preparation,
  fold-owned origin/stop, the shared Chat image/media policy, the dialect-owned
  reasoning field and the Chat target/encoder for every no-rewrite dialect plus
  Mistral and DeepSeek have landed.
- **Next up:** OpenRouter Chat replay adoption, then Perplexity and Hyperbolic;
  typed rewrites, Responses, the native decoder and citations follow.
- **Phase status:** Phases 0–5 are complete with their registered deferrals;
  Phase 6 is in progress; Phases 7–16 wait. Fixture extraction belongs to the
  phase needing each fixture. The detailed phase roll-up is linked below.
- **Pin:** `vendor/rig`, rig-core **v0.44.0**,
  `2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`.
- **Inventory:** 4,066 rows — 3,173 ported / 170 intentional divergences /
  723 missing; triage ceiling 667. Generated manifests: 2,688 API items and
  1,378 tests. Missing rows can lag implementation; read their source/spec refs.
- **v0.43:** complete and released as `0.43.0`; do not reopen its phases.

### Plan files (status, and what is being worked on)

| File | Status / read when |
| --- | --- |
| [v44.md — Phase 6](v44.md#phase-6--history-replay-native-provenance-and-citations) | **in progress** — feature checklist and registered deferrals; read the Phase 6 item being worked on |
| [Next: OpenRouter Chat](parity/next/openrouter-chat.md) | **not started** — exact source/spec files, red-first cases and completion criteria |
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

**Last landed — 2026-11-29, Phase 6 slice 12: DeepSeek Chat replay adoption.**
The configured direct/routed DeepSeek wire now uses the shared target and native
history encoder. Native reasoning and signatures replay only for a current own
turn; foreign/stale turns rebuild canonically and failed turns are omitted.
The existing finalizer now matches the pin: it removes forced choices only when
the merged model/thinking mode enables thinking, without mutating messages or
injecting empty content/call indexes. Eight new characterization examples cover
those rules, call/result identity, media downgrades and encoded requests through
both driver paths. The old public typed builder still has its compatibility
contract; retirement is registered in Phase 11.

**Pick up next: OpenRouter Chat replay-target adoption.** Follow the
[bounded handoff](parity/next/openrouter-chat.md) for exact files and red-first
cases. Compare its legacy body rewrite with the pinned native path before
adoption; the table toggle alone does not establish correct finalization.
Perplexity and Hyperbolic follow. Groq, Mira, llama.cpp, Moonshot and Hugging Face
still need their nontrivial typed rewrites moved onto the native path before
adoption. Responses, native decoder/writer integration, citations and adoption
guards follow; Phases 7–14 still wait.

**Not claimed by these slices:** the original 14 Chat `history_tests.rs` tests
remain missing until their full decoder/dialect assertions pass. The v0.43 Chat
decoder still writes legacy typed metadata. Native decoder/writer adoption and
exact end-to-end history tests are registered in Phases 6–8; neither source
adoption guard is signed off. Legacy `from_openai_request_params` and its
issuer/positional readers serve the unadopted dialects and public typed
compatibility surface; their retirement stays registered in Phase 6/8.

Four gates pass: 651 lint files, 4,899 examples, 4,066 inventory rows. Suite log:
`/private/tmp/crig-deepseek-replay-final.log`; cache `/private/tmp/crig-gate-cache`.
Inventory: 3,173 ported / 170 divergences / 723 missing; ceiling 667.
Preserve unrelated `.env.enc.json` and `shard.lock`; never stage either.

### Next up (ordered candidates)

1. OpenRouter, then Perplexity and Hyperbolic: reconcile each body-only rewrite
   with the pinned native path. Adopt one dialect per atomic feature. Then
   move the five nontrivial typed rewrites onto the native path and adopt them.
2. Adopt the Responses wire's policy and finish the native decoder/writer
   integration, citations and the source adoption guards. Synthetic stored-native
   characterization does not sign off the original decoder/dialect history tests.
3. Phases 7–14 consume the shared substrate and wire the remaining provider
   options. Phases 15–16 close non-core scope, corpus reconciliation and release.

### Gate baseline

Last measured green: **651 lint files; 4,899 examples; 4,066 inventory rows**.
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

DeepSeek Chat replay adoption: eight characterization examples, the pinned
finalizer and both encoded routed-driver paths; all four gates green. Slices
5–11 adopted OpenAI, Azure, every no-rewrite dialect and Mistral. Detailed
completed-slice evidence is in Phase 6 of [v44.md](v44.md); older evidence is in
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
