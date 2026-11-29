# crig Parity Roadmap

Read this file at the start of a session. Follow only the links needed for the
current feature; historical notes are not part of the resume checklist.

## Where we are

- **Last landed:** Chat image rule and media policy
  (2026-11-28, Phase 6 slice 7).
- **Current focus:** Phase 6 — history replay, native provenance and citations.
  Native values/lifecycle, shared history adaptation, completion preparation,
  fold-owned origin/stop, the Chat target/encoder for OpenAI and Azure, and the
  shared Chat image/media policy have landed.
- **Next up:** adopt the remaining no-rewrite Chat dialects, starting with xAI;
  see **Pick up here** below.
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

**Last landed — 2026-11-28, Phase 6 slice 7: Chat image rule and media policy.**
The pinned `image_rule` table now lives in one place,
`Wire::Chat::ImagePolicy`: every dialect maps onto the vendor whose catalog
entry and naming rule decide whether its models read images (OpenAI's documented
rule on OpenAI and Azure, each vendor's own `reads_images` beside its provider,
text-only for DeepSeek and Mira, and a "reads them" default otherwise), with
OpenRouter's `vendor/model` split reading the gateway's own row first. The
pinned `ReplayTarget::encodes` media matrix replaced the port's four-line
approximation: video now travels as a URL or typed data except to OpenAI, Azure
and Mistral, a PDF travels as data or as a URL OpenRouter and Mistral fetch, a
file id only where the dialect takes one, and Cohere/Ollama's images-only
exception is stated. Eight characterization examples cover the table, each
vendor's pinned naming rule, the gateway split, image/audio/video/document
carriage and the assistant-turn refusal; Moonshot's own unlisted-id test drained
one ledger row (missing 724 → 723, ceiling 668 → 667). The policy is
behavior-neutral for the adopted dialects — OpenAI and Azure answer identically
under it — and no dialect was adopted by this slice.

**Pick up next: adopt the remaining no-rewrite Chat dialects, starting with xAI.**
`Dialects::XAI` has `BodyRewrite::None`, a catalog vendor and a pinned rule, and
its Chat wire is reachable through `OpenAIConfig#chat`; add it to
`ChatWire::ADOPTED_DIALECTS` and characterize the configured wire: image policy
per Grok line, video carriage, whole non-composite call ids (xAI is not OpenAI),
native/foreign turns and both actual routed driver paths. Then Together, Venice,
Doubleword, Copilot, Z.AI, MiniMax and Xiaomi MiMo (the last also needs the
dialect's own `reasoning_field` quirk read before the catalog lookup), each with
its own characterization. The rewrite dialects (Mistral, DeepSeek, OpenRouter,
Perplexity, Hyperbolic, Mira, Groq, llama.cpp, Moonshot, Hugging Face) still
wait for the typed `prepare` seam to run on the target path. Keep
`spec/crig/providers/openai/wire/{chat_replay,chat_azure_replay,chat_media_policy}_spec.cr`,
the vendor rule specs and the shared history/native/preparation suites green.
Responses and citations, the native decoder/writer integration and both source
adoption guards still wait.

**Not claimed by this slice:** the original 14 Chat `history_tests.rs` tests
remain missing until their full decoder/dialect assertions pass. The v0.43 Chat
decoder still writes legacy typed metadata. Native decoder/writer adoption and
exact end-to-end history tests are registered in Phases 6–8; neither source
adoption guard is signed off. Legacy `from_openai_request_params` and its
issuer/positional readers serve the unadopted dialects and public typed
compatibility surface; their retirement stays registered in Phase 6/8.

Four gates pass: 644 lint files, 4,866 examples, 4,066 inventory rows. Suite log:
`/private/tmp/crig-media-test.log`; cache `/private/tmp/crig-gate-cache`.
Inventory now: 3,173 ported / 170 divergences / 723 missing; ceiling 667.
Preserve unrelated `.env.enc.json` and `shard.lock`; never stage either.

### Next up (ordered candidates)

1. Adopt the no-rewrite Chat dialects one at a time (xAI first, then Together,
   Venice, Doubleword, Copilot, Z.AI, MiniMax, Xiaomi MiMo), reusing the shared
   adapter, the native history encoder and the image/media policy now in place.
2. The rewrite dialects once the typed `prepare` seam runs on the target path.
3. Finish native decoder/writer integration, citations and source adoption
   guards. Synthetic stored-native characterization does not sign off original
   decoder/dialect history tests.
4. Phases 7–14 consume the shared substrate and wire the remaining provider
   options. Phases 15–16 close non-core scope, corpus reconciliation and release.

### Gate baseline

Last measured green: **644 lint files; 4,866 examples; 4,066 inventory rows**.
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

Chat image rule and media policy: the pinned `image_rule` table, each vendor's
`reads_images` and the full `encodes` matrix, with eight characterization
examples; all four gates green. Before it, Azure's and OpenAI's Chat adoption.
For earlier feature evidence, use the [history index](parity/history/README.md).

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
