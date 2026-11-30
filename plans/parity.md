# crig Parity Roadmap

Read this file at the start of a session. Follow only the links needed for the
current feature; historical notes are not part of the resume checklist.

## Where we are

- **Last landed:** xAI Responses native replay and shared vendor API
  (2026-11-29, Phase 6 slice 22).
- **Current focus:** Phase 6 — history replay, native provenance and citations.
  Native values/lifecycle, shared history adaptation, completion preparation,
  fold-owned origin/stop, the shared Chat image/media policy, the dialect-owned
  reasoning field and the Chat target/encoder for every no-rewrite dialect plus
  Mistral, DeepSeek, OpenRouter, Perplexity, Hyperbolic, Groq, Mira, llama.cpp, Moonshot and Hugging Face have landed.
  OpenAI and xAI Responses now use the shared native
  target/input through configured direct and routed driver paths.
- **Next up:** OpenRouter Responses target/native-input adoption;
  the remaining Responses dialects, native decoder/writer and citations follow.
- **Phase status:** Phases 0–5 are complete with their registered deferrals;
  Phase 6 is in progress; Phases 7–16 wait. Fixture extraction belongs to the
  phase needing each fixture. The detailed phase roll-up is linked below.
- **Pin:** `vendor/rig`, rig-core **v0.44.0**,
  `2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`.
- **Inventory:** 4,066 rows — 3,181 ported / 169 intentional divergences /
  716 missing; triage ceiling 658. Generated manifests: 2,688 API items and
  1,378 tests. Missing rows can lag implementation; read their source/spec refs.
- **v0.43:** complete and released as `0.43.0`; do not reopen its phases.

### Plan files (status, and what is being worked on)

| File | Status / read when |
| --- | --- |
| [v44.md — Phase 6](v44.md#phase-6--history-replay-native-provenance-and-citations) | **in progress** — feature checklist and registered deferrals; read the Phase 6 item being worked on |
| [Next: OpenRouter Responses](parity/next/openrouter-responses.md) | **not started** — exact source/spec files, red-first cases and completion criteria |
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

**API direction:** follow the pinned vendor API. Migrate callers and remove old
interfaces; historical compatibility-retention entries are debt to retire, not
requirements to preserve. See [AGENTS.md](../AGENTS.md#public-api-direction).

**Last landed — 2026-11-29, Phase 6 slice 22: xAI Responses/native vendor API.**
The configured xAI direct/routed Responses wires share native input, identity,
reasoning dependency and stored-continuation behavior with OpenAI. The contract
uses xAI's vision lookup and refuses image file IDs while retaining document
IDs and system messages in input. Twelve replay cases capture both driver modes.
The shared vendor client replaces xAI wrappers, typed serializer/parser and
media factories; API/HTTP/media/agent/env assertions migrate. Shared agent model
handles honor a stored vendor route and its composition capability. One provider
name row drains; native decoder/history/adoption guards remain owed.

**Pick up next: OpenRouter Responses target and native input.** Follow the
[bounded handoff](parity/next/openrouter-responses.md). Extend the shared
Responses target/input/body using its OpenAI contract and configured system/media
rules. Capture direct Responses and explicitly routed Responses requests in both
modes; OpenRouter defaults to Chat. Copilot/Azure/Codex Responses and native
decoder/writer integration, citations and guards follow. Phases 7–14 still wait.

**Not claimed by these slices:** the original 14 Chat `history_tests.rs` tests
remain missing until their full decoder/dialect assertions pass. The v0.43 Chat
decoder still writes legacy typed metadata. Native decoder/writer adoption and
exact end-to-end history tests are registered in Phases 6–8; neither source
adoption guard is signed off. Legacy `from_openai_request_params` and its
issuer/positional readers serve the unadopted dialects and public typed
compatibility surface; their retirement stays registered in Phase 6/8.

Four gates pass: 655 lint files, 5,033 examples, 4,066 inventory rows. Suite log:
`/private/tmp/crig-xai-responses-gates.log`; cache `/private/tmp/crig-gate-cache`.
Inventory: 3,181 ported / 169 divergences / 716 missing; ceiling 658.
Preserve unrelated `.env.enc.json` and `shard.lock`; never stage either.

### Next up (ordered candidates)

1. OpenRouter Responses target/native input, then the other dialects: reuse the
   shared history adapter and pinned identity/context policies, one atomic slice.
2. Finish native decoder/writer integration, citations and source adoption guards.
   Synthetic stored-native characterization does not sign off original decoder/
   dialect history tests. Retire remaining typed readers with their real consumers.
3. Phases 7–14 consume the shared substrate and wire the remaining provider
   options. Phases 15–16 close non-core scope, corpus reconciliation and release.

### Gate baseline

Last measured green: **655 lint files; 5,033 examples; 4,066 inventory rows**.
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

xAI Responses and its shared vendor API landed in slice 22. OpenAI Responses
started the native Responses queue in slice 21; Chat adopters finished in slice 20.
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
