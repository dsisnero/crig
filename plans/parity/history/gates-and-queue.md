# Gate and queue snapshot before the split

**Status: archived snapshot (2026-11-28).** Historical figures and next steps
are preserved as recorded; resume only from [the live roadmap](../../parity.md).

### What is left, at a glance

The gap is now the **whole v0.44.0 delta**: 369 changed `rig-core` paths (119
added, 221 modified, 27 deleted, 2 renamed) and 69 commits since the v0.43.0 pin
— `+66,335 / −57,485` lines. The v0.43.0 port was closed at 3,880 `ported` / 0
`missing` / 0 `partial` / 202 documented divergences and released as `0.43.0`;
that work is done and is not a queue.

| Where | Size | What it is | Standing |
| --- | ---: | --- | --- |
| Ledger | 724 rows | `missing` ids carrying the phase that owns them | registered by the Phase 0 re-base; drained phase by phase |
| Ledger | 4,066 rows | 3,172 `ported`, 170 documented divergences | `make inventory` green |
| Phases 1–2 | — | Make room (`Usage.cost`, constructors, the non-exhaustive guard) and the typed generation options | **landed** 2026-11-23, with four deferrals registered in the phases that own them |
| Phase 3 | 117 paths | The model catalog and connect-by-reference (the `P3` stack step) | **complete** — every slice, checklist item and Phase 1's catalog-priced deferral landed |
| Phases 4–6 | — | Provider options, the one raw shape, history replay (the rest of `P1…P6`) | **Phase 4 complete** (§12.3's setters registered in Phases 8/9/15); **Phase 5 complete** (eighteen slices: the `ReplyExtras` door, the reassembler mechanism, the eight family documents, the one `raw` shape with its parity harness, the nine streamed-extras parity cells, and the driver's one-step fold); **Phase 6 in progress**, shared history adapter landed; completion preparation/fold-owned provenance implemented; Azure Chat replay adoption next |
| Phases 7–14 | 232 paths | The provider wires and the shared layers that consume 2–6 | not started |
| Phases 15–16 | — | Non-core crate decisions, corpus, reconciliation, release gate | mostly not started (Phase 0's triage landed) |

**The order is not negotiable.** `TYPED_OPTIONS`' stack is cumulative: Phase 2
(`GenerationOptions`) changed every completion wire's encode — which is why each
wire now answers `Refuse` until its provider phase maps the options — Phase 3
supplies the catalog facts those answers read, Phase 4 replaces per-provider
setters, Phase 5 changes what a streamed `raw` is, and Phase 6 adds the history
entry a wire encodes. A provider wire ported before the stack reaches it is ported
twice.

**The v0.43 drain stays closed; the v0.44 drain is new work.** v0.43's rows are
`ported` or a documented `intentional_divergence`, with two ratchets holding the
marker and `in_progress` buckets at zero. The v0.44 re-base carried 2,328 of them
over, moved 9, and dropped 1,754 (recorded in `v44_delta_symbols.tsv`); the 889
rows left in the new bucket are the re-base's own registration, less the 849 that
Phases 1–5 have drained — not a reset of old work.

**The four ledger guards stay green as the floor, not as the goal:**
`spec/crig/ledger_refs_spec.cr` fails on evidence pointed at another provider's
source; `spec/crig/ledger_boilerplate_spec.cr` holds the deferred-test phrase at
zero; `spec/crig/ledger_triage_spec.cr` holds the re-base's own triage markers
at 0 and the `in_progress` bucket at a hard zero. A re-base that only satisfies
them has not been done: a row must name the cell that covers it or the gap it
stands for.

**Before writing any code:** `make format && make lint && make test` must be
green, and `make inventory` is green on the re-based ledger (4,066 items). Keep
`CRYSTAL_CACHE_DIR` off the repo volume
(`CRYSTAL_CACHE_DIR=/private/tmp/crig-gate-cache`), and read
[Environment](../../parity.md#environment) first if the drive has dropped — it has dropped
repeatedly, and the recovery is move the session to `/private/tmp`,
`diskutil mount disk4s1`, move back, then re-run the gate that died. A plan or
ratchet edit made just before a drop can be lost even though `git` keeps its own
copy: after a remount, re-read the phase bullets you just wrote against the
files before trusting them.

### Next up (ordered candidates)

1. **Phase 6 Azure Chat target adoption, then remaining provider replay and
   legacy-reader retirement.** OpenAI's own Chat descriptor/encoder now uses the
   shared preparation/replay path. Extend its target for Azure's call-id/media
   policy, then replace each remaining issuer/positional reader with its adopter.
   Native decoder/indexed-writer adoption remains explicitly owed.
2. **Then Phase 6 citations and adoption guards.** Eighteen audited Phase 5
   runtime/citation gaps and both source guards remain missing; replay descriptor
   and no-finish verdict landed in slice 4. Cross-check the dated reconciliation
   against the current ledger. **Phases 7–14 still wait for Phase 6's substrate.**
3. **Phases 7–14 then consume the stack**, each phase replacing the baseline
   `Refuse` answers in its wires (Phases 8–11) and flipping their rows in
   `spec/crig/completion/option_matrix_spec.cr`. That is also when the two
   `options-precedence` source guards can go green, because they need every
   completion wire on `request_params`.
4. **Phase 15's non-core decisions and Phase 16's release gate close the
   release**: `shard.yml` to `0.44.0`, the changelog entry and the tag, in that
   order, in the closing commit.

**Deferred, already registered (do not start them out of turn):** the agent half
of #2723 (Phase 7), §12.1's Chat/OpenRouter caching knobs (Phase 11), Anthropic's
`top_level_cache_control` (Phase 10), the rest of `ToolName` (Phase 12),
remaining native fold/replay adoption (Phase 6), the four `rig-agent`
types #2735 marks (Phase 7), #2691's Bedrock/Vertex halves (Phase 15), and the
two marker traits' extras cells (`ProviderExtension`, `ReplyExtras` — they flip as
the remaining extensions land). Phase 1's catalog-priced cache path is **done**
(Phase 3's close-out).

**Already registered — do not re-port:** every v0.43.0 phase is closed; the
`Provider`/`Has*`/`BoxedHttpClient` items in
[plans/next-target.md](../../next-target.md) are **still not in the pin** (re-checked
against v0.44.0: `grep -rn 'trait Provider\b\|trait Has[A-Z]\|BoxedHttpClient'
vendor/rig/crates/rig-core/src/` finds nothing), so they stay post-v0.44 work;
v0.44.0's own client work (#2691's consistent constructors, the verify move) is
Phase 3, not a revival of the collapse; and the `VerifyClient` traits, the serde
wall and `StopReason`/`turn_failure` are each registered in their phase's
**Deferred into this phase** list.

### Gate baseline

```bash
crystal tool format --check src spec   # must be clean
ameba src spec                         # 644 files, 0 failures (~3 min first compile)
crystal spec                           # 4849 examples, 0 failures, 0 errors
make inventory                         # 4,066 items tracked, 0 stale
```

The Crystal-side numbers were measured green in the
2026-11-28 session (Phase 6 slice 5, OpenAI Chat replay):
**644 linted files, 0 failures; 4,849 examples, 0 failures, 0 errors** (2–10
minutes on the internal cache, depending on machine load). `ameba` inspects `src` **and** `spec`, so its
file count grows with every new source and spec file.

`make inventory` is green on the re-based ledger:

```text
Port inventory check passed (4066 items tracked).
Source parity check passed (2688 API items tracked).
Test parity check passed (1378 tests tracked).
```

The ledger's header says `# baseline=v0.44.0 (2d1071e0…)` and its rows are 3,172
`ported`, 170 `intentional_divergence` and 724 `missing` (the drain, registered
by phase). The three ledger specs — `ledger_triage_spec.cr` (ceiling 668),
`ledger_refs_spec.cr` and `ledger_boilerplate_spec.cr` — are green; re-measure
the other gates rather than asserting them.

The suite reads upstream's cassette corpus (`vendor/rig/crates/rig-cassette/
fixtures/cassettes`) in place, with one exception: recordings the pin deleted but
a cell still needs live in `spec/cassettes/` and resolve first
(`Crig::Cassette.path_for`). Today that is `openai/truncated_turn_matrix` (16
files), deleted upstream when the corpus was reshaped in v0.44.0; see
`spec/cassettes/README.md`.

The upstream side of the adversarial gate was `cargo test -p rig-core` in
`vendor/rig` at the pinned `v0.43.0` commit; after the pin it must be run against
`v0.44.0`'s `2d1071e0`. The gates use
`CRYSTAL_CACHE_DIR=/private/tmp/crig-gate-cache` to keep build artifacts on the
internal volume; the full suite needs loopback HTTP access for the provider
integration servers.
`ameba` and `crystal spec` compile the whole project; give them long timeouts
(15–20 minutes for a full `crystal spec` here). Two compiles must not share a
`CRYSTAL_CACHE_DIR`: the second replaces the first's runner binary and the first
dies with `crystal-run-spec.tmp: No such file or directory`, which reads like a
crash. And watch free disk space: with `/private/tmp` full, three probe-building
cells in `evals_spec`/`examples_spec` fail with `No space left on device` — clear
the stale `/private/tmp/crig-*-cache` directories first. The checkout is on the external
`extreme_ssd` volume: if a run dies with an `Input/output error` or a missing
working directory, confirm the mount (`mount | grep extreme_ssd`), remount it,
and re-run — that is the environment, not a red test. Under heavy machine load a run
can stall without printing (load average 60+); re-run under a calmer machine
before treating a stall or an abort as a failure.
