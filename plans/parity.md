# crig Parity Roadmap

Read this file at the start of a session. Follow only the links needed for the
current feature; historical notes are not part of the resume checklist.

## Where we are

- **Last landed:** dialect-owned Chat reasoning field
  (2026-11-28, Phase 6 slice 9).
- **Current focus:** Phase 6 — history replay, native provenance and citations.
  Native values/lifecycle, shared history adaptation, completion preparation,
  fold-owned origin/stop, the Chat target/encoder for OpenAI, Azure and xAI, the
  shared Chat image/media policy and the dialect-owned reasoning field have
  landed.
- **Next up:** adopt the remaining no-rewrite Chat dialects (Together, Venice,
  Doubleword, Copilot, Z.AI, MiniMax, Xiaomi MiMo); see **Pick up here** below.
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

**Last landed — 2026-11-28, Phase 6 slice 9: the dialect-owned reasoning field.**
`Chat::Quirks` now carries `reasoning_field`, as the pin's quirks do: DeepSeek's
and Xiaomi MiMo's thinking models take `reasoning_content` back on every
assistant message (pi). `ReplayTarget#reasoning_field` reads it first, then the
compatible-configuration DeepSeek-host rule, then the catalog lookups — the
pinned order, where the quirk used to be missing and the host check stood in for
it. Xiaomi MiMo's registered dialect now states its own quirks instead of the
baseline. Four characterization examples pin the order and prove the shared
encoder writes the empty field onto an assistant message; three failed against the
old lookup before it landed. All four gates pass (651 lint files, 4,875 examples,
4,066 rows). No row moved.

**Pick up next: adopt the remaining no-rewrite Chat dialects.** Together, Venice,
Doubleword and Copilot set `BodyRewrite::None` and need no per-dialect rule (all
fall to the "reads them" default); Z.AI, MiniMax and Xiaomi MiMo have their
`reads_images` and (for MiMo) their reasoning field in place. Add each to
`ChatWire::ADOPTED_DIALECTS` with its configured wire, image/media, reasoning-field
and driver characterization in `spec/crig/providers/openai/wire/`. Copilot builds
its wire from `OpenAIConfig.with_key(Dialects::COPILOT, token)` (a token without
`proxy-ep` keeps the default host) and its non-codex models answer on Chat. The
rewrite dialects (Mistral, DeepSeek, OpenRouter, Perplexity, Hyperbolic, Mira,
Groq, llama.cpp, Moonshot, Hugging Face) adopt only after the typed `prepare`
seam also runs on the target path: `ChatWire#encode`'s target branch skips it
today, so their body rewrites would be lost. Then adopt Responses, finish native
fold/decoder integration, citations and adoption guards. Keep the five Chat
replay/media/field specs, each vendor's rule spec and the shared
history/native/preparation suites green.

**Not claimed by these slices:** the original 14 Chat `history_tests.rs` tests
remain missing until their full decoder/dialect assertions pass. The v0.43 Chat
decoder still writes legacy typed metadata. Native decoder/writer adoption and
exact end-to-end history tests are registered in Phases 6–8; neither source
adoption guard is signed off. Legacy `from_openai_request_params` and its
issuer/positional readers serve the unadopted dialects and public typed
compatibility surface; their retirement stays registered in Phase 6/8.

Four gates pass: 651 lint files, 4,875 examples, 4,066 inventory rows. Suite log:
`/private/tmp/crig-field-test.log`; cache `/private/tmp/crig-gate-cache`.
Inventory: 3,173 ported / 170 divergences / 723 missing; ceiling 667.
Preserve unrelated `.env.enc.json` and `shard.lock`; never stage either.

### Next up (ordered candidates)

1. Adopt the remaining no-rewrite Chat dialects one at a time (Together, Venice,
   Doubleword, Copilot, Z.AI, MiniMax, Xiaomi MiMo), reusing the shared adapter,
   the native history encoder, the image/media policy and the dialect-owned
   reasoning field now in place.
2. The rewrite dialects once the typed `prepare` seam runs on the target path.
3. Finish native decoder/writer integration, citations and source adoption
   guards. Synthetic stored-native characterization does not sign off original
   decoder/dialect history tests.
4. Phases 7–14 consume the shared substrate and wire the remaining provider
   options. Phases 15–16 close non-core scope, corpus reconciliation and release.

### Gate baseline

Last measured green: **651 lint files; 4,871 examples; 4,066 inventory rows**.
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

Dialect-owned Chat reasoning field: the pinned lookup order, DeepSeek's and Xiaomi
MiMo's quirk, and the encoder's empty field, with four characterization examples;
all four gates green. Before it, xAI's Chat adoption, then the shared image rule
and media policy, then Azure's and OpenAI's adoption. For earlier feature
evidence, use the [history index](parity/history/README.md).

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
