# crig Parity Roadmap

Read this file at the start of a session. Follow only the links needed for the
current feature; historical notes are not part of the resume checklist.

## Where we are

- **Last landed:** the remaining no-rewrite Chat adopters
  (2026-11-28, Phase 6 slice 10).
- **Current focus:** Phase 6 — history replay, native provenance and citations.
  Native values/lifecycle, shared history adaptation, completion preparation,
  fold-owned origin/stop, the shared Chat image/media policy, the dialect-owned
  reasoning field and the Chat target/encoder for every no-rewrite dialect have
  landed.
- **Next up:** the rewrite dialects need the typed `prepare` seam on the target
  path; then Responses, the native decoder and citations. See **Pick up here**.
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

**Last landed — 2026-11-28, Phase 6 slice 10: the remaining no-rewrite Chat
adopters.** Together, Venice, Doubleword, Copilot, Z.AI, MiniMax and Xiaomi MiMo
join `ChatWire::ADOPTED_DIALECTS`, so every dialect whose quirks set no body
rewrite now runs the one `ReplayTarget`/`HistoryEncoder` through its configured
wire; only the rewrite dialects stay on the registered legacy path. Six
characterization examples cover the whole table at once: the descriptor door per
dialect, each vendor's image rule (`glm-4.6` no, `glm-4.5v` yes; `minimax-m2` no,
`minimax-m1` yes; `mimo-v2-flash` no, `mimo-v2-omni` yes; the rest read them),
whole foreign call ids with result pairing, own-vs-foreign turns, Xiaomi MiMo's
`reasoning_content` on every assistant message, and Copilot's actual unary and
streamed drivers. Four provider fixtures moved to the pinned model — a same-model
turn replays the provider item it arrived in, a foreign turn replays canonical
text — and Together's empty-history cell now expects the pinned
`EncodeError`/`no provider-compatible messages` refusal instead of the retired
issuer filter's `ProviderError`. All four gates pass (651 lint files, 4,881
examples, 4,066 rows). No ledger row moved.

**Pick up next: the rewrite dialects, which need the typed `prepare` seam first.**
`ChatWire#encode`'s target branch builds the body from `HistoryEncoder` and skips
`prepare(typed)` — the step that folds Groq's native tools, refuses llama.cpp's
specific tool choice, steers Moonshot's `required`, qualifies Hugging Face's
model and rebuilds Mira's parameters. Adopting Mistral, DeepSeek, OpenRouter,
Perplexity, Hyperbolic, Mira, Groq, llama.cpp, Moonshot or Hugging Face therefore
means running that typed rewrite on the native path (or folding it into body
finalization) before the dialect can leave its legacy encoder; upstream's
`messages`/`assistant` and its `finalize` both run for every dialect, so this is
a port of the seam, not a divergence. After that, adopt Responses, finish the
native fold/decoder integration, citations and the adoption guards. Keep the six
Chat replay/media/field specs, each vendor's rule spec and the shared
history/native/preparation suites green.

**Not claimed by these slices:** the original 14 Chat `history_tests.rs` tests
remain missing until their full decoder/dialect assertions pass. The v0.43 Chat
decoder still writes legacy typed metadata. Native decoder/writer adoption and
exact end-to-end history tests are registered in Phases 6–8; neither source
adoption guard is signed off. Legacy `from_openai_request_params` and its
issuer/positional readers serve the unadopted dialects and public typed
compatibility surface; their retirement stays registered in Phase 6/8.

Four gates pass: 651 lint files, 4,881 examples, 4,066 inventory rows. Suite log:
`/private/tmp/crig-adopters-test.log`; cache `/private/tmp/crig-gate-cache`.
Inventory: 3,173 ported / 170 divergences / 723 missing; ceiling 667.
Preserve unrelated `.env.enc.json` and `shard.lock`; never stage either.

### Next up (ordered candidates)

1. The rewrite dialects: run the typed `prepare` seam on the target path, then
   adopt them one at a time, reusing the shared adapter, encoder, media policy and
   dialect-owned reasoning field.
2. Adopt the Responses wire's policy and finish the native decoder/writer
   integration, citations and the source adoption guards. Synthetic stored-native
   characterization does not sign off the original decoder/dialect history tests.
3. Phases 7–14 consume the shared substrate and wire the remaining provider
   options. Phases 15–16 close non-core scope, corpus reconciliation and release.

### Gate baseline

Last measured green: **651 lint files; 4,881 examples; 4,066 inventory rows**.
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

The remaining no-rewrite Chat adopters: seven configured wires on the one policy,
six table-driven characterization examples and four provider fixtures moved to the
pinned native model; all four gates green. Before it, the dialect-owned reasoning
field, xAI's adoption, the shared image rule and media policy, then Azure's and
OpenAI's adoption. For earlier feature evidence, use the
[history index](parity/history/README.md).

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
