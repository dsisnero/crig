# crig Parity Roadmap

> **Start here.** New session? Read the [Where we are](#where-we-are) block
> below for the current focus and the next feature, then confirm the working
> tree and a clean baseline (see [Session continuity](#session-continuity)).

The detailed, feature-sized checklist is [plans/v44.md](./v44.md) — the live
phase. This file records where the work stands, is the first thing a session
reads, and indexes the per-area plan files (see
[Plan files](#plan-files-status-and-what-is-being-worked-on) below); the v0.44
and v0.43 phase roll-ups and the closed release plans live in `plans/parity/`.
Per-symbol state lives in `plans/inventory/`, not here.

Status legend: `complete`, `in progress`, `not started`.

## Where we are

**Resuming with a small context window?** Read this section top to bottom: the
plan-files row says which phase is live, [Pick up here](#pick-up-here-next-session)
names the next feature and its files, then run the four commands under
[Gate baseline](#gate-baseline). That is enough to pick up;
[plans/v44.md](./v44.md) has the per-item checkbox detail and `plans/inventory/`
has per-symbol state (its `missing` rows lag the code — verify against `spec/`
before trusting one).

**The pin moved to v0.44.0 on 2026-11-23 and the ledger is re-based onto it.**
`vendor/rig` is at `2d1071e0e0c602f994e9d6cfd8cf5faea6f53650` (`v0.44.0`, tagged
2026-10-07); [plans/v44.md](./v44.md) opened with the 369-row path delta and the
6,097-row per-declaration drift, and Phase 0's re-base has landed:
`make inventory` is **green at 4,066 rows** — 3,172 `ported`, 170
`intentional_divergence` and **724 `missing`**, each registered with the phase
that owns its file. The marker ceiling in `spec/crig/ledger_triage_spec.cr` moved
0 → 1,738 in the re-base and fell to 1,682 across Phases 1–2's drains; it rose
once, **1,682 → 1,687**, when §12.1's deletion re-pointed five Anthropic caching
cells that upstream now drives through `cache(Short/Long)`, and Phases 3–5's
slices took it to 769, Phase 6 slice 1 to 756, slice 2 to 724, slice 3 to 679, slice 4 to 669, and slice 5 to **668** — every move, up or down,
is recorded in the commit that made it. The generated manifests are 2,688 API
items and 1,378 tests.

**Phase 0's triage and re-base are done** — only its fixture extraction and the
surviving-corpus re-read remain, and the phase that needs a fixture owns it.

**Phase 1 is closed** (six slices: the cost of a turn, the vector-search surface,
the media constructors, the typed tool name, the `#[non_exhaustive]` guard, the
streamed vocabulary's own read-back). Two items left it by registration: the
catalog-priced cache path is **Phase 3's** (`Catalog::Pricing`) and the agent half
of #2723 (`MultiTurnStreamItem`, which has no JSON door at all) is **Phase 7's**.

**Phase 2 is closed** except two knob deletions whose replacement ships with
their wire: §12.1's Chat `prompt_caching`/`OpenRouter` caching rewrite go with
**Phase 11**'s `cache` mapping and Anthropic's `top_level_cache_control` with
**Phase 10**'s. Everything else landed in eight slices, all of it under
`src/crig/completion/options/` plus its carrier: the typed `GenerationOptions`
and its six enums, `OptionFields`/`Mapping`/`OptionMap`, the `map_options` door
(an abstract def on a completion-only marker, included by all nine completion
wires) with its compile-time walk, the request field, the one merge
(`FinalBody.request_params`), the pre-encode `prepare` check, the `option_matrix`
golden, and the Anthropic automatic-caching deletion.

**Phase 3 is complete** — every slice, every checklist item and Phase 1's
catalog-priced cost deferral: the `ProviderId` **catalog variant**
(`Kind::{Registered,CatalogOnly}` over `CatalogOnly::ALL`, `ProviderId.catalog`,
`#registered?`, `#served_by`, nilable `format`/`config`/`api_key_env`, with
`ProviderRef.registered` refusing a catalog-only id); **the catalog itself**
(`src/crig/catalog/`, `models.json` byte-identical to the pin, 1,422 rows over 26
vendors); **its validation half plus Guarantee 4** (`ModelSpec#validate`, the two
`refusal` doors, and the walk that resolves every public model constant in
`Catalog.builtin`); the **connect-by-reference** door (`ModelSelector`,
`ConnectError`, `Registry.connect`, `ProviderConfig#base_url`); #2691's
`with_key` and the verify cell; the listing-warning cell; and the
**catalog-priced cost path** (`Operation::Priced`).

**Phase 4 is complete** (twenty-three slices): the provider-options vocabulary
(`ProviderOptions`, `ExtensionOptions`, `OptionsError`) with `Descriptor#api` and
the provider layer in the merge; Guarantee 3's `extras-off-decode-path` guard;
and **all twenty-one provider extensions** with the conformance walk. §12.3's
provider-setter deletions are **registered in the phases that can land them** (a
setter may only go once its wire reads the typed option through
`Merge.param`): Gemini's Interactions `previous_interaction_id`/`agent`/
`agent_config` in Phase 9, the Responses `store`/`conversation` in Phase 8,
Bedrock's `guardrail` and Candle's overrides in Phase 15. The `map_options`
halves go with their wires (OpenAI's in Phase 8,
Anthropic's/Cohere's/Ollama's in Phase 10, Gemini's in Phase 9, the
OpenAI-shaped read-through's in Phase 11).

**Phase 5 is complete after eighteen slices; Phase 6 is live.** Its first
slice landed native provenance values; **slice 2 landed native block/message
lifecycle**, the five original native tests, versioned projections and stale-item
invalidation, opaque storage, flattened assistant origin/stop, `StopReason`/
`turn_failure`, and malformed tool-argument normalization. Seventeen new examples;
32 rows drained in slice 2. **Slice 3 landed the shared target-aware history
adapter**, all 17 original history tests, replay policies, identity-keyed wire
ids and error results: 28 new examples, 45 rows drained (missing 737; ceiling
679). **Slice 4 adds completion preparation and fold-owned origin/stop** (21 new
examples, 12 rows drained; missing 725, ceiling 669). **Slice 5 adds OpenAI
Chat replay-target/encoder adoption** (12 characterization examples, one row
drained; missing 724, ceiling 668). **Next: other dialect replay adoption
and legacy-reader retirement**, then citations and adoption guards. Legacy issuer/positional planning,
metadata/serde readers and the opaque writer remain registered in Phases 6/7.
Phase 5 landed the **`ReplyExtras` door**
(a reply carries the route that answered and its own document, so
`CompletionResponse#extras`/`#extras_lossy` read a provider's typed view only
through its own marker) drained **nineteen** registered cells; the **document
mechanism** (`Wire::Document::{Reassemble, Unreassembled, Reassembling}`, frame-
typed, named by every wire, fed by both the unary and the streamed driver paths,
which record `opened.document || reassembler.finish` as the reply's `raw`); the
first family rebuild, **Ollama's** `/api/chat` document, which deletes that
wire's decoder-written interim record; **OpenAI Responses'** document, which
rebuilds the `Response` a unary body is from the events a stream states — items
filling an empty terminal `output`, fields beside a lifecycle `response` kept,
the status its terminal names — behind `ResponsesClassifier`, the one shape door
the decoder and the document now share; **Cohere's native chat document**,
which rebuilds the `/v2/chat` body from a stream (parts, plan, calls and
citations by index, log probabilities, the end's finish reason and usage) with
the vocabulary upstream lists; **Anthropic's Messages document**, which rebuilds
the `Message` a unary reply is (blocks by index, streamed tool input settled at
the block's stop, citations, the usage folded over the skeleton) on every
Messages dialect; **Gemini Interactions' document**, which rebuilds the
interaction resource a stream states (`steps` by index, lifecycle fields, the
streamed argument JSON settled at its step's stop) by shape alone, retiring the
decoder's interim record; and **Gemini GenerateContent's document**, which folds
the `generateContent` body a chunk stream adds up to (candidates by index, a text
run joined into one part with its signature, citations appended, the last
non-null value of every other field), retiring that decoder's record too; and the
**OpenAI Chat document**, which folds the `chat.completion` body a chunk stream
adds up to on every dialect (choices by index, deltas into messages, tool calls
merged by index, reasoning details and list fields appended, `object` restated as
the unary tag), retiring that decoder's record as well; and **Cohere's router**,
which hands each frame to the reassembler of the API whose shape it has (the
native chat document or the OpenAI Chat one) and so closes the set — every
document upstream has is now rebuilt here; and **the one `raw` shape**, whose
parity harness (`test_utils/raw_parity`'s `comparable`/`raw_pair`/
`assert_parity`) now checks 92 recorded pairs one cell each and walks the corpus
for a turn answered both ways with no row. **Slice 18 closed the remaining
registrations**: two ports (one existing behavior, one sparse-usage fix), 56 real gaps registered
in Phases 6–7; see
[Pick up here](#pick-up-here-next-session). **Ollama split mapping landed in slice
17**, including fixes that keep request JSON unchanged across encodes.
The out-of-tree vendor decoder landed in slice 16; the runtime/replay adoption
guards remain in Phase 6 until actual fold/provenance and provider replay adoption. **The triage/WARN guards
landed in slice 15**, with nine specs over the shipped source and synthetic
capture/scope cases. **The serde
wall landed in slice 14**, with raw and typed JSON reads guarded by 128 justified
patterns and stale entries rejected. The driver's one-step fold landed too,
retiring the interim decoder-record channel: a reply's `raw` is the transport's
body, else the wire's reassembler, recorded when the reply *ends*. The nine streamed-extras parity cells landed too, with two
real bugs they caught: the route-dispatching wire named no reassembler (so every
reply through `OpenAIConfig#completion` had no document) and a streamed reply lost
its route (so route-keyed extras read the wrong half).

The 724 `missing` rows include discovery renames and real gaps. Each phase
starts by reading the pin, sweeping the port and checking its specs before
re-pointing a row. The Phase 5 audit proved why similar names and partial
final-value coverage cannot stand in for the whole upstream contract.

**The v0.43.0 port is complete and released as `0.43.0`** (Phase 13 closed it on
2026-11-21): its ledger was 3,880 `ported` / 0 `missing` / 0 `partial` / 202
documented divergences, and the four gates plus
`scripts/verify_parity_adversarial.sh` were green against the v0.43.0 pin. Its
record is below under **Superseded** and in
[`plans/parity/v43-active.md`](./parity/v43-active.md); do not re-open its
phases.

**Restart after checking the drive** (this checkout lives on the external
`exFAT` volume `extreme_ssd`, which has dropped repeatedly under sustained IO —
see [Environment](#environment) for the symptoms and the recovery):

```bash
mount | grep extreme_ssd     # must show diskNsM on /Volumes/extreme_ssd
git status --short           # only .env.enc.json and shard.lock, never staged
git log --oneline -3         # the last completed feature commit
make format && CRYSTAL_CACHE_DIR=/private/tmp/crig-gate-cache make lint test
make inventory               # green: 4,066 rows (3,172 ported / 724 missing)
```

An `Input/output error`, a `Device not configured` mid-run (a lint that dies on
`temp/crystal-cache/…`, a `crystal spec` that errors across dozens of examples
and then cannot read its own working directory), a missing working directory, or
a `crystal spec` that dies compiling its own temp binary is the **volume**, not a
red test: remount (`diskutil mount /dev/diskN sM`, retrying; First Aid if it
refuses), then re-run the gate. A remount often needs nothing more than waiting:
the mount table can still list the volume while every IO fails, so verify with a
write (`echo x > /Volumes/extreme_ssd/probe && rm …`) before believing it, and
re-run the gate serially rather than alongside another run. Find the device with `diskutil list | grep extreme_ssd`. Two details
worth knowing: `diskutil mount` can print `Volume on diskNsM failed to mount`
while the volume nevertheless appears — check `ls /Volumes` and write a file
before believing it — and the tool layer cannot shell into a working directory
that does not exist, so while the volume is out the session has to move
(`session_move`) to a path that does, remount, and move back.

`make clean` clears the cache/temp artifacts an interrupted run leaves — but on
this volume deleting a few hundred of them can itself stall, so retry it (a
plain `rm -rf temp/crystal-cache` can hang for minutes and time the tool call
out; it does not need to finish before the gates run, because the gates set
`CRYSTAL_CACHE_DIR` and never read that directory). Keep
the Crystal cache **off** the volume too:
`CRYSTAL_CACHE_DIR=/private/tmp/crig-<topic>-cache make lint test`. A stale
`temp/crystal-cache` left inside the repo (the Makefile's default when the
variable is unset) makes even `ameba` fail with `Unable to get file info:
'temp/crystal-cache/…dwarf': Input/output error`, which reads like a lint
failure and is not one.

A run blocked on this volume sits at **0% CPU** for a long time and still
finishes: a full `crystal spec` took 37 minutes at the end of a session that had
already dropped the drive three times. Check `ps -o etime,%cpu` before deciding
a run is hung, and let it run — killing it wastes the whole compile.

Expect `ameba` 644 files and `crystal spec` 4,849 examples after Phase 6 slice 5
(2026-11-28), with zero failures/errors. A full `crystal spec`
takes 3–10 minutes on this volume; two compiles must never share a `CRYSTAL_CACHE_DIR` (the second
overwrites the first's runner binary and the first dies with `crystal-run-spec
.tmp: No such file or directory`, which is not a test failure). The disk matters
too: when `/private/tmp` fills up, three probe-building cells in `evals_spec` and
`examples_spec` fail with `No space left on device` — clear the stale
`/private/tmp/crig-*-cache` directories and re-run.

Two artifacts of a past outage are expected and are **not** problems: a
`temp.broken/` directory at the checkout root (a filesystem-damaged
`temp/crystal-cache`, renamed and excluded through `.git/info/exclude` until a
`diskutil repairVolume` can clear it) and, on the volume, whatever
`git status --short` reports for `.env.enc.json` and `shard.lock` — never stage
either.

### Plan files (status, and what is being worked on)

| File | Area | Status |
| --- | --- | --- |
| [`plans/v44.md`](./v44.md) | **v0.44.0 checklist — the live plan** | **in progress** — Phases 0–5 complete with their explicit deferrals registered; **Phase 6 is live**, native lifecycle and shared history adaptation landed; completion preparation/fold-owned provenance implemented; Azure Chat replay adoption next. Phase 5 closed in slice 18 after 58 rows were audited (the original 57 plus one Copilot registration): 2 ports, 20 gaps owned by Phase 6 and 36 by Phase 7. |
| [`plans/parity/v44-active.md`](./parity/v44-active.md) | v0.44.0 phase status + exit conditions | **in progress** — Phases 0–5 complete; **Phase 6 live** (shared history adapter landed; completion preparation/fold-owned provenance implemented; Azure Chat replay adoption next); Phases 7–16 not started |
| [`plans/v44_phase_0_triage.md`](./v44_phase_0_triage.md) | v0.44.0 delta triage detail (Phase 0) | **in progress** — path delta, drift report and re-base recorded; deletion triage open |
| [`plans/v43.md`](./v43.md) | v0.43.0 checklist, per item | **complete — Phase 13 closed it on 2026-11-21**, and `0.43.0` is released. Its ledger closed at 3,880 `ported` / 0 `missing` / 0 `partial` / 202 divergences, and the four gates plus `scripts/verify_parity_adversarial.sh` were green against `rig-core` v0.43.0. Do not re-open any landed phase's work. |
| [`plans/parity/v43-active.md`](./parity/v43-active.md) | v0.43.0 phase status roll-up + exit conditions | complete (every phase it rolls up has landed) |
| [`plans/parity/v42-historical.md`](./parity/v42-historical.md) | v0.42.0 plan, all phases | complete — closed, do not restart |
| [`plans/parity/v41-and-earlier.md`](./parity/v41-and-earlier.md) | v0.41.0 – v0.39.0 plans | complete — closed |
| [`plans/v43_phase_0_triage.md`](./v43_phase_0_triage.md) | v0.43.0 delta triage detail (Phase 0) | complete |

Only one phase is live at a time. Resume from **Pick up here** below, take the
item it names in `plans/v44.md`, and refresh this file's **Where we are** block
plus the `plans/parity/v44-active.md` phase row when the item or phase lands.

### Pick up here (next session)

**Last landed — 2026-11-28, Phase 6 slice 5: OpenAI Chat replay adoption.**
OpenAI's own Chat dialect now attaches `Chat::ReplayTarget` to direct and routed
descriptors. Actual driver preparation uses it; `Chat::HistoryEncoder` reads
assistant provider items only through `AssistantContent#replay`, with
identity-keyed WireIds and canonical call arguments. Shared tool/schema/body
construction is reused rather than a second request builder. Twelve
characterization examples cover native/current/stale/foreign turns, failure
omission, custom calls, paired normalized ids, UTF-16 hash vectors, model/media
fallbacks and both actual routed driver paths. All four gates pass (644 lint files, 4,849 examples, 4,066 inventory rows).

**Pick up next: Azure OpenAI Chat target adoption.** Read pinned
`providers/openai/wire/chat.rs::ReplayTarget` and `wire/dialects.rs`'s Azure
policy. Sweep `src/crig/providers/openai/wire/chat/` and
`src/crig/providers/azure.cr` / `src/crig/providers/azure/`, and read the
ledger's refs. Extend the existing target policy to Azure rather than creating
a second encoder: Azure shares OpenAI's image rule and video refusal, but
non-composite provider call ids stay whole (only OpenAI's truncate to 40).
Attach the target to Azure's descriptor and characterize the actual configured
wire, per-request model override, normalized call/result ids and media fallback.
Keep `spec/crig/providers/openai/wire/chat_replay_spec.cr`, Azure specs and the
shared history/native/preparation suites green. Other Chat dialects, customized
rewrites and Responses then adopt their policies; citations and the adoption guards remain.

**Not claimed by this slice:** the original 14 Chat `history_tests.rs` tests
remain missing until their full decoder/dialect assertions pass.
The v0.43 Chat decoder still writes legacy typed metadata. Native decoder/
writer adoption and exact end-to-end history tests are registered in Phases 6–8;
neither source adoption guard is signed off. Legacy `from_openai_request_params`
and its issuer/positional readers serve the remaining dialects and public typed
compatibility surface; their retirement stays registered in Phase 6/8.

Four gates pass: 644 lint files, 4,849 examples, 4,066 inventory rows. Suite log:
`/private/tmp/crig-chat-replay-test-final.log`; cache `/private/tmp/crig-gate-cache`.
Inventory now: 3,172 ported / 170 divergences / 724 missing; ceiling 668.
Preserve unrelated `.env.enc.json` and `shard.lock`; never stage either.

**State, in one sentence.** `vendor/rig` is pinned to `rig-core` **v0.44.0**
(`2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`); the ledger is re-based onto it
(**4,066 rows: 3,172 `ported`, 170 `intentional_divergence`, 724 `missing`**,
every missing row naming the phase that owns it); **Phases 0, 1 and 2 are
landed** (their deferrals are registered in the phases that own them),
**Phases 3–5 are complete** and **Phase 6 is live**: Phase 3's catalog
and connect-by-reference, Phase 4's twenty-three slices — the
provider-options vocabulary (`ProviderOptions`, `ExtensionOptions`,
`OptionsError`) with `Descriptor#api` and the provider layer in the merge, the
`extras-off-decode-path` guard (Guarantee 3), and **all twenty-one provider
extensions** (Groq's, llama.cpp's, OpenAI's, OpenRouter's, Anthropic's,
Gemini's, Xiaomi MiMo's, DeepSeek's, Perplexity's, ChatGPT's, Copilot's, xAI's,
Together AI's, Moonshot's, Azure OpenAI's, MiniMax's, Z.AI's, Mistral's,
Cohere's, Venice's and Ollama's) with the conformance walk. **Phase 5 is complete
with eighteen slices landed** — the reply-extras door (nineteen cells), the
frame-typed reassembler mechanism on both driver paths, Ollama's `/api/chat`
document, OpenAI Responses' document behind the shared classifier, Cohere's
native chat document, Anthropic's Messages document on all five dialects,
Gemini Interactions' document behind the shape-only route, Gemini
GenerateContent's document, OpenAI Chat's document on every dialect, Cohere's
router over the native and Compatibility APIs, and the one `raw` shape with its
parity harness (92 recorded pairs, one cell each, plus the corpus walk) — so
**every document upstream has is rebuilt here and agrees with the unary body it
mirrors**; and **the nine streamed-extras parity cells**, which fold one turn both
ways and compare the typed extras — they caught two bugs the document parity could
not see (the route wire named no reassembler; a streamed reply lost its route).
**The driver's one-step fold** has landed as well (the interim decoder-record
channel is gone; `raw` is the transport's body, else the wire's rebuild, recorded
when the reply ends). **The serde wall landed in slice 14** (`spec/crig/serde_wall_spec.cr`,
`spec/support/serde_wall.cr`, `spec/serde_policy_allowlist.txt`): seven cells and
128 justified parse patterns, including typed reads; malformed and stale entries
fail. **The triage/WARN guards landed in slice 15**
(`spec/crig/driver_adoption_spec.cr`, `spec/support/driver_adoption.cr`): nine
specs using Crystal's syntax parser plus a conservative macro-literal fallback.
**Slice 16 landed the out-of-tree vendor decoder's two original cells**
(`spec/crig/driver/out_of_tree_decoder_spec.cr`, `spec/support/out_of_tree_wire.cr`):
interleaved calls retain their late ids and close order; the vendor document is
exact on unary and streamed paths when the transport reports none. The document
assertion was red before attaching the reassembler. **The runtime/replay source
guards moved to Phase 6**, with their current stand-ins and required specs: they
need integrated `Origin`, `ReplayTarget` and `AssistantContent.replay`. The
Origin value landed in P6 slice 1; its runtime adoption and the replay APIs
remain absent. Both rows remain `missing`; a scan of absent API names would be vacuous.
**Slice 17 landed Ollama's split raw placement**:
`Wire::Chat#encode` now uses `FinalBody.request_params` and the upstream seven
`TOP_LEVEL` keys. Raw `num_ctx` beats typed options under `options`; endpoint
keys stay top-level, raw tools append, and schema waits for tool results. The
request-reuse tests found two shared merge bugs (raw tools removed from the
request and nested provider options overwritten through aliases), both fixed
with owned JSON copies. Four cells drained in slice 17. **Slice 18 reconciled all remaining
Phase-5-assigned rows (original 57 plus one differently-worded Copilot row)** (2026-11-26):
`plans/inventory/v44_phase5_reconciliation.tsv` records each exact upstream ID,
stand-in, required green specs and the unmet assertion. One existing final-value
behavior is proven by `spec/crig/operation/fragment_reconciliation_spec.cr`.
Copilot's recorded-stream extras cell exposed a sparse-usage decode bug; the
pin's default-zero reasoning token field is now honored, and the original
filter assertion passes in `spec/crig/providers/copilot/extension_spec.cr`;
**56 stay missing** (20 now registered in Phase 6, 36 in Phase 7). Phase 5 is
complete by implementation plus explicit registration of these remaining items,
not by claiming the new writer/native/citation APIs exist. At that close,
missing was 827 and the marker ceiling was 769. **Phase 6 slice 1 landed the native value substrate** (2026-11-27):
`src/crig/completion/native/` provides `Api`, `Origin`, `Fingerprint`, `Native`,
`Opaque`; eleven red-first specs cover their JSON laws, exact route identity,
lenient stored metadata and sorted-key/whole-number FNV. Fixed Rust vectors pin
float digits, negative zero, exponent thresholds, subnormals, UInt64 and Unicode.
Thirteen declaration rows ported (missing 827 → 814, ceiling 769 → 756).
**Slice 2 then landed native block/message lifecycle:** all five original
native tests plus stale edits, local-id projection, concrete native slots and
assistant turn helpers; `StopReason`/`turn_failure`; malformed tool arguments
with raw text and readable partial objects. Seventeen new examples, 32 rows
ported (missing 814 → 782, ceiling 756 → 724). Legacy storage/readers and opaque
writer adoption are registered in Phases 6/7, not declared equivalent.
**Slice 3 landed the shared target-aware history adapter:** all 17 original
history tests plus eleven policy/identity/request cases; exact replay/pairing/media
and system policies; identity-keyed `WireIds`; error results. Twenty-eight new
examples, 45 rows drained (missing 782 → 737, ceiling 724 → 679).
**Slice 4 adds actual preparation and fold-owned provenance (2026-11-28):**
replay descriptors, routed/returned prepared requests on both driver paths,
resolved model and upper-layer context, origin/stop/errors in responses and
agent history, preserved copies/JSON and the original unknown-finish cells.
Twenty-one new examples; 12 rows drained (missing 725; ceiling 669).
**Slice 5 adds OpenAI Chat target/encoder adoption (2026-11-28):** direct and
routed descriptors use shared preparation, identity-keyed ids and the native
replay door. Twelve characterization examples; missing 724, ceiling 668.
**Pick up next: Azure Chat target, then remaining provider replay adopters.**
Other built-in wires and the public legacy typed history surface remain on their
registered issuer/positional path. Native decoder/writer integration and exact
provider history cells stay owed in Phases 6–8. All four gates pass (644 lint files, 4,849 examples, 4,066 inventory rows).
The `map_options` halves go with their wires (OpenAI's `options.rs`,
1,585 lines / 34 rows, in Phase 8; Anthropic's in Phase 10; Gemini's in Phase 9).

**What the 2026-11-24 session did** (`git log --oneline` has the detail):

- **Phase 3, slice 2** — the catalog itself (`src/crig/catalog/`):
  `Catalog` (entries sorted by vendor then id, `get`/`find`/`find_vendor`/
  `resolve`/`merge`/`each`, plus `lookup`/`lookup_snapshot`/`reads_images_or`/
  `split_reference`/`vendor_of`/`undated`), `Row` (JSON::Serializable, with its
  `rig` object `Strict` so an unknown fact is an error as upstream's
  `deny_unknown_fields` makes it), `ModelSpec`, `Pricing` + `#cost`,
  `ReasoningSupport`, `CacheSupport`, `Modalities`, `Sampling`, `Compat`,
  `CatalogError`, and `models.json` copied byte for byte from the pin. Four specs:
  `models_json_spec.cr` (the copy is the pin's, 1,422 rows over 26 vendors, sorted
  and unique, the nine `KEYS` renames, one known row's facts),
  `catalog_spec.cr` (the seven lookup cells), `model_spec_spec.cr` (row → spec,
  the unknown-fact error, a catalog-only entry) and `pricing_spec.cr` (the cost
  arithmetic). Ceiling 1,684 → 1,654. Two findings: the checked-in data is
  already in rig's vendor names (so `KEYS` renames nothing in it), and `cohere` +
  `ollama` are skipped — upstream registers both as OpenAI-shaped selections,
  this build keeps them native, and Phase 11 now carries the flip to 28
  vendors / 1,492 rows.
- **Phase 3, slice 3** — the catalog validates and Guarantee 4's walk:
  `ModelSpec#validate` answers upstream's `UnsupportedOption` (nil when the model
  takes what the request sets) and `ReasoningSupport#refusal`/
  `CacheSupport#refusal` state each sentence it can refuse, ported from the two
  upstream cells plus the four reasons those cells do not reach
  (`spec/crig/catalog/validation_spec.cr`). Guarantee 4's walk
  (`spec/crig/catalog/guarantee_four_spec.cr`) reads every `NAME = "value"`
  constant in `src/crig/providers/**`, tells a model id from a URL, a credential
  variable, a version, a header, a JSON key and a mime type by name and value (as
  upstream's guard does), and resolves each in `Catalog.builtin` under its
  provider's vendor: **450 walked, 309 resolved, 141 registered** with exact
  counts and the phase that closes each (Together 90, Ollama 24, Cohere 19,
  Anthropic 3, Mistral 3, DeepSeek 2), so a new constant fails until it is
  catalogued or registered and a registered one that becomes catalogued fails
  until the record shrinks. #2704's two constants (`DEEPSEEK_FLASH`,
  `GEMINI_3_8_FLASH`) are in and priced. Nine ledger rows drained, ceiling
  1,654 → 1,645.
- **Phase 3, slice 4** — connect-by-reference:
  `Providers::Registry::{ConnectError, ModelSelector}` and `Registry.connect`
  (`src/crig/providers/registry/{connect_error,model_selector,connect}.cr`) — a
  selector is a catalog entry or a reference in either grammar, a catalog-only
  provider is refused naming the companion crate that serves it, and the doors
  delegate to `ProviderConfig#completion_model`. Also `ProviderConfig#base_url`/
  `#with_base_url` (#2700). Seven upstream cells ported
  (`spec/crig/providers/registry/{connect,base_url}_spec.cr`): both connect
  cells, both base-URL cells, the vendor-identity pair and the repeated-field
  refusal. Twelve ledger rows drained, ceiling 1,645 → 1,633.
- **Phase 3, the last two items** — #2691 and the listing warning:
  `AnthropicConfig.with_key(dialect, api_key)` replaces
  `with_dialect(api_key, dialect)` so both families build a provider from a
  dialect the same way (every call site follows, plus a cell pinning the order);
  `a_rejected_verification_keeps_its_reply` is ported (a 500/529/429 keeps its
  reply and `Retry-After`, a 401/403 is the credential verdict and still keeps
  the reply, its request id and its non-retryability); and
  `tests/model_listing_warnings.rs` is ported for what it tests — the cursor
  guards' **absence** on a listing the provider ends, the rig#2339 regression,
  added red against a simulated exhaust-time warning (the plan's item said
  something the tree does not). Two ledger rows drained, ceiling 1,633 → 1,631.
  The `VerifyClient` traits are kept as a recorded divergence, and #2691's
  Bedrock/Vertex halves are registered in Phase 15.
- **Phase 3, the catalog-priced cost path** — the phase's last item and Phase 1's
  deferral: `src/crig/operation/priced.cr` (`Operation::Priced`) keeps a
  provider-reported cost and otherwise prices a reply's counters at
  `Catalog::Pricing#cost` for the requested model (falling back to the reported
  model, then a dated snapshot), skipping the providers the catalog does not bill
  (ChatGPT, Copilot, Ollama). The fold attaches it in `Turn#response`, where
  upstream calls `priced`. The catalog installs its price through a hook rather
  than being required by the fold — the catalog's entries carry `ProviderId`s, so
  requiring it from `operation` pulled the provider tree in ahead of the client
  capability modules, and a probe building one file alone failed to load (that
  failure is what the three provider client files' new `require` of
  `client/verify` also fixes). Cells: `completion_cost_spec.cr` ports the four
  upstream cost cells; the `ollama` half is asserted as the Phase 11 gap the
  catalog's shape spec pins. Ceiling 1,631 → 1,627; Phase 5's registration of the
  four cells is corrected there.
- **Phase 4, slice 1** — the provider-options vocabulary and its merge:
  `src/crig/completion/options/{provider_options,extension_options,options_error,
  reply_extras,provider_extension}.cr` — per-provider entries of sections with the
  typed options' refusal check (a closure; equality compares sections and failure
  messages only), `ExtensionOptions` stating `#provider`/`#sections` (data, not a
  serde derive)/`#unsupported`, `OptionsError`, `ReplyExtras` + `reply_field`.
  `Crig::Wire::Descriptor` gained the **`api`** a route section is keyed by, and
  the layer is read in all three merge sites that must agree — `Merge.check` (a
  failed entry, then each refusal named `"<provider>.<section>.<field>"`),
  `FinalBody.request_params` (between the mapped options and
  `additional_params`) and `Merge.param`. `CompletionRequest#provider_options`/
  `#provider_option` carry it, written only when a provider has an entry. Cells:
  `provider_extension_spec.cr` ports ten upstream cells through a fake two-route
  provider. Sixteen ledger rows drained, ceiling 1,627 → 1,611; the two marker
  traits and the extras cells stay `missing` until the first real extension lands.
  **Slice 2** then landed Guarantee 3's mechanism:
  `spec/crig/completion/extras_off_decode_path_spec.cr` walks the provider tree
  and fails on any typed-view name outside an `extension` module (checked red by
  adding a real violation and reverting it).
- **Phase 4, slice 2** — Guarantee 3's mechanism:
  `spec/crig/completion/extras_off_decode_path_spec.cr` walks every provider
  source file, exempts only `extension.cr`/`extension/` paths, and fails on
  `ExtensionOptions`, `ReplyExtras`, `ProviderExtension`, a qualified
  `::Extension` or a `module Extension` declared elsewhere — so no encoder or
  decoder can read a typed view. Checked red by adding a real violation and
  reverting it; Gemini's cache-extension `struct Extension` is deliberately not
  matched.
- **Phase 4, slice 3** — Groq's provider extension, the first real one:
  `src/crig/providers/groq/extension.cr` holds the marker
  (`Providers::Groq::Extension`: `PROVIDER`, `Options`, `Extras`), `GroqOptions`
  over one shared section (`reasoning_format`/`include_reasoning` mutually
  exclusive, `search_settings`, `citation_options`), `SearchSettings`,
  `CitationOptions` and `GroqExtras`; it reuses the provider's existing
  `Groq::ReasoningFormat` instead of adding a second enum. Cells:
  `spec/crig/providers/groq/extension_spec.cr` (the options as the body the merge
  writes through Groq's real wire, the exclusivity both ways, "no leaf the request
  or a mapped option owns", and the extras from a recorded reply including the
  sparse, empty-list and wrong-shape cases), plus the conformance walk in
  `provider_extension_spec.cr` reading the marker's three names. Two real findings:
  a `false` option value is set and must be written (the merge cell caught it),
  and `reply_field` did not index arrays, so `/choices/0/...` read as absent —
  JSON pointers index arrays now. Twenty-four ledger rows drained,
  ceiling 1,611 → 1,587.
- **Phase 4, slice 4** — llama.cpp's provider extension:
  `src/crig/providers/llamacpp/extension.cr` — the marker, `LlamaCppOptions`
  over a shared section of eleven fields (chat-template arguments,
  `reasoning_format` in kebab case, `n_probs`, `samplers`, `top_k`, `min_p`,
  `typical_p`, the three Mirostat fields, `id_slot`, `timings_per_token`) and
  `LlamaCppExtras` with `Timings` (nine counts and durations). Cells:
  `spec/crig/providers/llamacpp/extension_spec.cr` — every option through the
  provider's own wire, every reasoning word, unset left out and `false` written,
  and the timings read from a recorded reply. The walk carries both extensions
  now. Thirty-four ledger rows drained, ceiling 1,587 → 1,553.
- **Phase 4, slice 5** — OpenAI's provider extension, the largest:
  `src/crig/providers/openai/extension/{chat,responses}.cr` plus
  `extension.cr` — the Chat section (`ChatOptions`, `Prediction`, `Modality`,
  `AudioOutput`/`AudioFormat`, `WebSearchOptions`/`SearchContextSize`/
  `UserLocation`/`ApproximateLocation`, `PromptTokensDetails`/
  `CompletionTokensDetails`), the Responses section (`OpenAiResponsesOptions`,
  `ReasoningOptions`, `ContextManagement`, `PromptCacheOptions`,
  `AccessPrograms`, `CyberAccess`, `ItemPhase`), `Envelope`, and the marker with
  `OpenAiOptions`/`OpenAiShared`/`OpenAiExtras` over both routes and the shared
  section. The Chat wire now states `openai.chat` and the Responses wire
  `openai.responses`, which is what keys the sections. Cells:
  `spec/crig/providers/openai/extension_spec.cr` (21, each section's fields
  through the merge, the Chat section skipped on Responses with no warning, raw
  `additional_params` above a typed option, the reserved-leaf walk over three
  Chat wires, the extras from a recorded reply and from built Responses
  documents, and the field setter/section form equality) plus
  `spec/support/provider_extensions.cr`, the harness the remaining extensions
  reuse (upstream `test_utils/provider_extensions`). Four findings: the port
  already held five of these enums for the Responses wire, so they were
  **widened in place** (`Include` +3 members and the corrected
  `computer_call_output.output.image_url` reader spelling, `ReasoningMode` +
  `standard`, and `ReasoningContext`/`ReasoningSummaryLevel`/
  `TruncationStrategy` reused by name); `prediction: <struct>` and
  `UserLocation` are structs where upstream's single-variant tagged enums are,
  writing the same objects; and **a `false` option is set and must be written** —
  `store(false)` vanished from the shared section until the cell caught it
  (`logprobs(false)`/`background(false)` had the same shape); and **the route name
  cannot live on the marker** — a wire naming `Extension::API_CHAT` trips
  Guarantee 3's guard and a `NAME = "value"` constant for it trips Guarantee 4's
  walk, so both sides spell `"openai.chat"`/`"openai.responses"` where upstream
  does, and a cell asserts they agree. 100 ledger rows
  drained, ceiling 1,553 → 1,453; the two that stay are registered (the
  model-fact body check with OpenAI's `options.rs`, in this phase; the
  streamed-extras parity in Phase 5).
- **Phase 4, slice 6** — OpenRouter's provider extension:
  `src/crig/providers/openrouter/extension.cr` — the marker, the one shared
  section (`OpenRouterOptions`/`OpenRouterShared`: `provider`, `models`,
  `plugins`, `session_id`, `metadata`, `reasoning`, `top_k`, `min_p`, `top_a`,
  `repetition_penalty`, `user`), `ModelFallbacks` + `EmptyFallbacks`,
  `ReasoningExtra`/`ReasoningSummary` and `OpenRouterExtras` over both routes.
  Cells: `spec/crig/providers/openrouter/extension_spec.cr` (22 — the routing
  preferences as one `provider` object, every sampling knob, both routes reading
  the same entry, the reserved-leaf walk over two Chat wires, the fallback list
  beside the request's own model and its override, the empty-list refusal, raw
  `additional_params` above typed fallbacks, the streaming encode, and the extras
  from the recorded Chat and Responses replies). Three findings: **thirty-seven
  of its 85 rows were already ported** — the port carried the routing vocabulary
  (`ProviderPreferences`, `ProviderSort`, `ProviderSortConfig`, the thresholds,
  `MaxPrice`, `DataCollection`, `Quantization`, `SortPartition`) for this
  provider's request side, so the extension reuses it and the rows point at
  `provider_preferences_spec.cr`'s 40 cells; the extension's own name was
  **occupied by dead surface** (empty `OpenRouterExt`/`OpenRouterExtBuilder`
  structs with no upstream counterpart and no caller — retired here); and
  `EmptyFallbacks` is raised by the constructor where upstream returns
  `Err(EmptyFallbacks)`, the recorded fallible-builder divergence. 83 ledger rows
  drained, ceiling 1,453 → 1,370; two stay registered (the streamed-extras parity
  in Phase 5, `reasoning_exclude_joins_the_mapped_effort` in Phase 11).
- **Phase 4, slice 7** — Anthropic's provider extension, the measured slice:
  `src/crig/providers/anthropic/extension.cr` holds the marker
  (`Providers::Anthropic::Extension`: `PROVIDER`, `Options`, `Extras`, the seven
  `*_BETA` flags and the three-model `FAST_MODELS` list),
  `AnthropicOptions`/`AnthropicShared` over the one shared `*` section (the ten
  fields, each nested as the API spells it), the five enums (`InferenceGeo`,
  `Speed`, `SkillKind`, and `Fallbacks`/`ContainerParam` as kinds over their
  payloads, which is how the port states upstream's tagged and untagged enums),
  `TaskBudget`, `Skill`, `ContextManagement`, `McpServer`, `StopDetails`,
  `ServerToolUse`, `Container`, `AnthropicExtras` and `MessagesStop` (the
  `pub(crate)` stop-field reader Z.AI's and Minimax's extras will reuse). The two
  model-fact refusals come from the typed options' `#unsupported`
  (`"anthropic.*.top_k"` on a model whose catalog entry says `sampling: never`,
  `"anthropic.*.speed"` for fast mode on a model outside the three), so no
  `map_options` was needed. Cells:
  `spec/crig/providers/anthropic/extension_spec.cr` (19 — every option as the body
  the merge writes, both refusals plus the `OnUnsupported::Ignore` and
  request-model cases, `additional_params` above the typed layer, the
  reserved-leaf walk beside the wire's own encoder, a gateway reading its own
  entry, the extras from built replies including sparse and wrong-shape documents,
  and `claude_spec`'s one spelling rule). Five findings: the dead v0.43
  `AnthropicExt` retired for the marker (as OpenRouter's was); **`CacheCreation`
  reused** — the extras read the usage decode's `Usage::CacheCreation`, whose two
  fields now default to `0` as upstream's `serde(default)` does, which is what
  lets a sparse `usage.cache_creation` read; **`claude_spec` moved out of Phase 10**
  because the refusal hook reads it, and its row and a cell moved with it; the
  `_BETA` classifier had to be narrower than the plan said (`_BETA$` alone eats
  Together's `ZEPHYR_7B_BETA`, a real model id, so Guarantee 4's walk now requires
  the dated flag value too); and the route name is spelled on both sides
  (`"anthropic.messages"` in the extras' guard and in the Messages wire's
  `Descriptor#api`) with a cell pinning them, OpenAI's precedent — a constant would
  trip Guarantee 4's walk. The conformance walk now carries the API each marker's
  extras read, because Anthropic's refuse another route's document. 57 ledger rows
  drained, ceiling 1,370 → 1,313; three stay registered (the history container and
  the mapped-effort merge in Phase 10, the `ReplyExtras` door in Phase 5), and each
  portable half was ported under its own name.
- **Phase 4, slice 8** — Gemini's provider extension:
  `src/crig/providers/gemini/extension.cr` holds the marker
  (`Providers::Gemini::Extension`), one `GeminiOptions` over three sections
  (`"*"`, `"gemini.generate_content"`, `"gemini.interactions"`) whose
  `generationConfig` setters write the GenerateContent section's entries and
  whose section setters replace it, `GeminiShared`, `GenerateContentOptions`,
  `GeminiGenerationConfig`, the provider-side `GenerationConfig`/`ThinkingConfig`,
  `CandidateCount`, `MediaResolution`, the speech family, `InteractionsOptions`/
  `InteractionsGenerationConfig`, and `GeminiExtras` with the raw reply views
  (rating/feedback/modality counts, the grounding and URL-context families). The
  sweep paid again: **eleven declarations were re-pointed, not rewritten** — the
  family already carried `SafetySetting`, `ResponseModality`, `ImageConfig`,
  `CitationMetadata`/`CitationSource`, `LogprobsResult`/`TopCandidate`/
  `LogProbCandidate`, and `Interactions::AgentConfig`/`ThinkingSummaries`/
  `SpeechConfig`/`InteractionStatus`. Cells:
  `spec/crig/providers/gemini/extension_spec.cr` (32 — every option as the body
  the merge writes on the route that reads it, each route's section kept off the
  other, the raw layer above the typed entries, the reserved-leaf walk over both
  wires, both routes' reply views, and the two field-setter laws). Four findings:
  `HarmCategory` gained the request-only `HarmCategoryJailbreak` kind (its reply
  parse accepts `HARM_CATEGORY_JAILBREAK`) and, with `HarmBlockThreshold`, the
  `#to_interactions_wire` spelling the second route needs; `HarmBlockThreshold`
  had **no `to_wire` at all** (a plain Crystal enum serializes as
  `block_only_high`, so the reused `SafetySetting` wrote the wrong word) and
  gained the `BLOCK_ONLY_HIGH` spelling; `ImageConfig` and
  `Interactions::SpeechConfig` gained the builders upstream's types state; and
  every raw reply view states its `JSON::Field` camelCase key, because Crystal
  would write `token_count` (the cell reading `promptFeedback.blockReason` is
  what caught it). Both wires now state their API (`gemini.generate_content` /
  `gemini.interactions`), which is what keys the sections. 116 ledger rows
  drained, ceiling 1,313 → 1,197; **six cells stay registered** (all Phase 9's
  wire: the mapped `Reasoning` budget, the request's `temperature` in
  `generationConfig`, the body's `safetySettings: null`, `agent` replacing
  `model`, `continues_stored`, and the resume wire's refusal), each with its
  portable half ported under its own name.
- **Phase 4, slice 9** — Xiaomi MiMo's extension, the smallest:
  `src/crig/providers/xiaomimimo/extension.cr` — the marker
  (`Providers::XiaomiMimo::Extension`), `XiaomiMimoOptions` (no field, so
  `#sections` is empty and the request carries no entry — MiMo has no typed
  request option, its web search being a server tool in
  `additional_params.tools`), and `XiaomiMimoExtras`
  (`annotations` on the OpenAI-format route, the two stop fields on the Messages
  route read through the `Anthropic::MessagesStop` reader upstream reuses here,
  and an empty view — not an error — for any other API). Two findings: both of
  its cells read their extras off a response's `ReplyExtras` door, so both stay
  `missing` in **Phase 5** with the reads pinned by
  `spec/crig/providers/xiaomimimo/extension_spec.cr` meanwhile; and the empty
  v0.43 `XiaomiMimoExt`/`XiaomiMimoAnthropicExt` structs were retired for the
  marker (`XiaomiMimoAnthropicBuilder` stays — it is real config), with
  `Providers::XiaomiMimo::PROVIDER_NAME` added because both wires report it and
  the marker keys its options by it. 6 ledger rows drained, ceiling
  1,197 → 1,191.
- **Phase 4, slice 10** — DeepSeek's extension, the second extras-only one:
  `src/crig/providers/deepseek/extension.cr` — the marker
  (`Providers::DeepSeek::Extension`), `DeepSeekOptions` (no field: thinking and
  its effort are generation options, so nothing is written) and
  `DeepSeekExtras` (the two context-cache counters, the reasoning tokens and the
  backend fingerprint, read by pointer with `reply_text`/`reply_number`). The
  empty v0.43 `DeepSeekExt` and its `DeepSeekExtBuilder` (no upstream
  counterpart, no caller) are retired for the marker, and
  `Providers::DeepSeek::PROVIDER_NAME` is added — the marker keys its options by
  it, and the family's `ISSUER` now reads it instead of repeating the literal.
  Cells: `spec/crig/providers/deepseek/extension_spec.cr` (3 — the marker, the
  empty options leaving the wire's body byte-identical, and the extras read from
  the pinned `deepseek/portability_matrix/from_openai_responses` recording,
  which carries 256 / 247 / 25 and the fingerprint the upstream cell asserts).
  Two cells stay `missing` in **Phase 5**: the unary one reaches its extras
  through the response door (and asserts a foreign marker reads `None`), and the
  streamed one is already in the nine streamed-extras parity cells. 7 ledger
  rows drained, ceiling 1,191 → 1,184.
- **Phase 4, slice 11** — Perplexity's extension, the third extras-only one and
  the richest: `src/crig/providers/perplexity/extension.cr` — the marker
  (`Providers::Perplexity::Extension`), `PerplexityOptions` (no field: its Sonar
  Chat API was retired, so its request fields are left to `additional_params`)
  and `PerplexityExtras` (the cited URLs, the search results, the images, the
  follow-up questions, the per-request cost and the search-context size) with
  `SearchResult` and `PerplexityCost`. The empty v0.43 `PerplexityExt` is retired
  and `Providers::Perplexity::PROVIDER_NAME` added. Cells:
  `spec/crig/providers/perplexity/extension_spec.cr` (2 — the marker, and the
  recorded `perplexity/agent/completion_with_perplexity_options` reply, whose
  fifteen citations, fifteen results, five questions and `0.00508` cost are the
  values upstream's cell asserts). Both upstream cells stay `missing` in
  **Phase 5** (the response door, and the streamed parity list). 8 ledger rows
  drained, ceiling 1,184 → 1,176.
- **Phase 4, slice 12** — ChatGPT's extension, the first since Groq's whose cells
  are all whole: `src/crig/providers/chatgpt/extension.cr` — the marker
  (`Providers::ChatGPT::Extension`), `ChatGptOptions`/`ChatGptResponses` over the
  one `"openai.responses"` section the backend speaks (with `prompt_cache_key`,
  `client_metadata` and `access_programs`), and `ChatGptExtras`, the terminal
  response object's eight fields. It **reuses rather than restates**: the request
  side is the OpenAI extension's `AccessPrograms`/`CyberAccess`, and the reply
  side is its `Envelope` (with `ItemPhase`) — the view upstream keeps `pub(crate)`
  for exactly this provider, which the port's `Envelope` doc already anticipated.
  `Providers::ChatGPT::PROVIDER_NAME` lands here too: its ledger row claimed
  `ported` while citing `src/crig/providers` and a reconciliation note. Cells:
  `spec/crig/providers/chatgpt/extension_spec.cr` (3 — the marker, the fully set
  section writing no reserved leaf under the route its wire states, and the
  message phases with their nil cases). 10 ledger rows drained (8 declarations
  plus both cells), ceiling 1,176 → 1,166.
- **Phase 4, slice 13** — Copilot's extension, the fourth extras-only one:
  `src/crig/providers/copilot/extension.cr` — the marker
  (`Providers::Copilot::Extension`, keyed by the `copilot` dialect name its wires
  report; the provider-name constant stays a recorded divergence because this
  build routes with the literal), `CopilotOptions` (no field: its intent is a
  header the wire sets) and `CopilotExtras` with the billing object both routes
  carry (`CopilotUsage`/`TokenDetail`) and the Chat route's prompt filter
  verdicts. Cells: `spec/crig/providers/copilot/extension_spec.cr` (3 — the
  marker, and the two recorded replies, Chat and Responses, whose billing objects
  are the values upstream's cells assert: 38 input tokens at 0, and 73 at
  175 000 000 000 with `total_nano_aiu` 726 775 000). **All three upstream cells
  stay `missing`** in **Phase 5** — two read off the response door (one per
  route) and the third folds a recorded stream — with the reads pinned meanwhile.
  7 ledger rows drained, ceiling 1,166 → 1,159.
- **Phase 4, slice 14** — xAI's extension: `src/crig/providers/xai/extension.cr` —
  the marker (`Providers::XAI::Extension`, keyed by the `xai` dialect name),
  `XaiOptions`/`XaiShared` over the one shared section (`prompt_cache_key`, which
  routes requests sharing a prefix to the same cache, read by Chat and Responses
  alike) and `XaiExtras` (the cost in ticks of 10^-10 USD, the sources read, the
  server-side tool calls and their per-tool breakdown, read by pointer from
  `usage`). Cells: `spec/crig/providers/xai/extension_spec.cr` (6 — the marker, the
  key on each route with its wire's API, the reserved-leaf walk over three wires,
  and the two Responses recordings plus a built Chat reply). Three cells stay
  `missing` in **Phase 5** (two read off the response door, the third folds a
  hand-built stream) with their reads pinned meanwhile. One finding: the
  web-search recording states `num_sources_used: 0`, which upstream's cell does
  not assert — the read pins it. 10 ledger rows drained, ceiling 1,159 → 1,149.
- **Phase 4, slice 15** — Together AI's extension:
  `src/crig/providers/together/extension.cr` — the marker
  (`Providers::Together::Extension`, keyed by the `together` dialect name),
  `TogetherOptions`/`TogetherShared` over the one shared section of five
  top-level options (`chat_template_kwargs`, `top_k`, `min_p`,
  `repetition_penalty`, `safety_model`), and `TogetherExtras` (the reply's
  warnings and the first choice's reasoning). `Providers::Together::PROVIDER_NAME`
  lands with it. Cells: `spec/crig/providers/together/extension_spec.cr` (8 — the
  marker, each option at the top level, the reserved-leaf walk, and a built
  reply's extras, since no Together recording exists). One cell stays `missing` in
  **Phase 5** (it reads off the response door) with its read pinned meanwhile.
  18 ledger rows drained, ceiling 1,149 → 1,131.
- **Phase 4, slice 16** — Moonshot's extension:
  `src/crig/providers/moonshot/extension.cr` — the marker
  (`Providers::Moonshot::Extension`, keyed by the `moonshot` dialect name both of
  its wires report), `MoonshotOptions`/`MoonshotChat`/`MoonshotThinking` over the
  one `"openai.chat"` section (so its Anthropic-format Messages route reads none
  of it), `ThinkingKeep`, and `MoonshotExtras` — the choice usage and prompt
  token details on the OpenAI-format route, the stop fields on the Messages route
  through the shared `Anthropic::MessagesStop`. The empty v0.43 `MoonshotExt` is
  retired and `Providers::Moonshot::PROVIDER_NAME` added. Cells:
  `spec/crig/providers/moonshot/extension_spec.cr` (8 — the marker, the `keep`
  merge with a synthesized `thinking.type`, the key, the reserved-leaf walk, the
  Messages route reading nothing, both routes' reads and the field-setter law).
  Three cells are registered: `thinking_keep_joins_the_mapped_thinking` in
  **Phase 11** (its merge half ported) and the two extras ones in **Phase 5**.
  16 ledger rows drained, ceiling 1,131 → 1,115.
- **Phase 4, slice 17** — Azure OpenAI's extension:
  `src/crig/providers/azure/extension.cr` — the marker
  (`Providers::Azure::Extension`), `AzureOptions`/`AzureChat` over the one
  `"openai.chat"` section, and `AzureExtras`. It **reuses rather than restates**:
  the request side is `OpenAI::ChatOptions` (upstream's flatten) plus Azure's own
  `data_sources`, and the reply side is `OpenAI::PromptTokensDetails`/
  `CompletionTokensDetails` beside Azure's content-filter verdicts.
  `Providers::Azure::PROVIDER_NAME` (`azure.openai`, the name its wire reports and
  the catalog's vendor) lands with it. Cells:
  `spec/crig/providers/azure/extension_spec.cr` (6 — the marker, the data sources,
  OpenAI's fields on Azure, the reserved-leaf walk over two API versions, a
  content-filtered reply read through Copilot's recording — the one upstream
  reads too, since no Azure recording exists — and the field-setter law). One cell
  stays `missing` in **Phase 5** (the response door) with its read pinned. 19
  ledger rows drained, ceiling 1,115 → 1,096.
- **Phase 4, slice 18** — MiniMax's extension:
  `src/crig/providers/minimax/extension.cr` — the marker
  (`Providers::MiniMax::Extension`, keyed by the `minimax` dialect name both of
  its wires report), `MiniMaxOptions` with a section per route
  (`MiniMaxChat.reasoning_split` on `"openai.chat"`, `MiniMaxMessages.metadata_user_id`
  on `"anthropic.messages"`, nested under `metadata` as upstream's `Nested`
  writes it), and `MiniMaxExtras` — the split reasoning and MiniMax's status
  envelope on the OpenAI-format route, the stop fields on the Messages route
  through the shared `Anthropic::MessagesStop`. `Providers::MiniMax::PROVIDER_NAME`
  lands with it. Cells: `spec/crig/providers/minimax/extension_spec.cr` (7 — the
  marker, each route's option, the reserved-leaf walk over three Chat wires, both
  routes' reads, and the field-setter law including the written `false`). Two
  cells stay `missing` in **Phase 5** with their reads pinned. 18 ledger rows
  drained, ceiling 1,096 → 1,078.
- **Phase 4, slice 19** — Z.AI's extension:
  `src/crig/providers/zai/extension.cr` — the marker
  (`Providers::ZAI::Extension`, keyed by the `zai` provider name both of its wires
  report), `ZaiOptions` over the one `"openai.chat"` section (which its
  Anthropic-format Messages route never reads, so that route sends nothing),
  `ZaiChat` (`do_sample`, `request_id`, `user_id`, and `thinking` holding
  `clear_thinking`), `ZaiThinking` (which states `#empty?` so an unset object stays
  out of the body, as upstream's `is_empty` skip does) and `ZaiExtras` — the
  request id on the OpenAI-format route, the two stop fields on the Messages route
  through the shared `Anthropic::MessagesStop`. `Providers::ZAI::PROVIDER_NAME`
  (`zai`) lands with it. Cells: `spec/crig/providers/zai/extension_spec.cr` (9 —
  the marker with both wires' APIs pinned together, the three top-level options,
  the nested `clear_thinking` and its omitted empty object, the reserved-leaf walk
  over two Chat wires, both routes' reads, and the field-setter law with the
  written `false`). Three cells stay `missing`: two in **Phase 5** (they read off
  the response door) and `clear_thinking_joins_the_mapped_thinking` in **Phase 8**
  — the `thinking` type it joins is what that route's wire maps from `Reasoning`,
  so the cell is registered rather than weakened. Its reads are pinned here
  meanwhile. 19 ledger rows drained, ceiling 1,078 → 1,059. The sweep found no
  second implementation to replace: the port's only Z.AI-side stand-ins are the
  empty v0.43 `ZAiExt`/`ZAiAnthropicExt` structs, which this slice leaves in place
  (the plan measured Z.AI as retiring nothing) and which the marker does not
  shadow.
- **Phase 4, slice 20** — Mistral's extension:
  `src/crig/providers/mistral/extension.cr` — the marker
  (`Providers::Mistral::Extension`, keyed by `Providers::Mistral::PROVIDER_NAME`),
  `MistralOptions`/`MistralShared` over the one shared `*` section
  (`prompt_mode` — one-member `PromptMode` spelling `"reasoning"` —,
  `safe_prompt`, `prompt_cache_key`, `frequency_penalty`, `presence_penalty`
  and `prediction`), and `MistralExtras` with `MistralPromptTokens`: the
  service tier, the prompt's audio seconds, the older `num_cached_tokens`
  counter and the token details, read from the shared `usage` object of any
  route's reply (upstream's `_api` ignores the route, and so does the read).
  Two findings: `prediction` **reuses OpenAI's `Prediction`**, which the
  OpenAI extension already carried, rather than restating its one-variant
  tagged shape; and the dead v0.43 `MistralExt` (`mistral/client.cr`) is
  **retired** for the marker. Cells:
  `spec/crig/providers/mistral/extension_spec.cr` (10 — the marker, all six
  options, the reserved-leaf walk over two Chat wires, the written-`false`
  law, and the extras read from the recording the upstream cell reads:
  `mistral/multimodal_content/blocking_raw_model_sends_audio`, whose tier is
  `standard`, prompt audio 5 seconds and details 375 / 9 tokens). Two cells
  stay `missing` in **Phase 5** — the unary one reads off the response door and
  the streamed one needs this phase's one `raw` — with the unary read pinned
  in that spec. 22 ledger rows drained, ceiling 1,059 → 1,037.
- **Phase 4, slice 21** — Cohere's extension:
  `src/crig/providers/cohere/extension.cr` — the marker
  (`Providers::Cohere::Extension`, keyed by `Providers::Cohere::PROVIDER_NAME`),
  `CohereOptions` over the shared `*` section (the two penalties) and the native
  `"cohere.chat"` section (`citation_options.mode` as a nested object,
  `safety_mode`, `priority`, `k` and `logprobs`), `CitationMode`/`SafetyMode`
  spelling their SCREAMING_SNAKE words, and `CohereExtras` carrying the reply's
  `id`, `finish_reason`, billed units, tokens, `cached_tokens`, tool plan and log
  probabilities. The chat wire now states `api("cohere.chat")` — the native API
  it already encodes (`/v2/chat`) — which is what keys the section. **Two
  findings**: the extras' `BilledUnits`/`Tokens`/`Logprob` are stated **inside
  `module Extension`**, as upstream scopes them, because the family-level
  `Cohere::BilledUnits` name is already declared **twice** (the embedding reply's
  type and the legacy chat reply's, whose fields differ), so naming them at family
  level would read one shape where the other was meant — registered in Phase 10
  with the legacy reply types' retirement; and the marker's key cannot be checked
  against the catalog yet, because `ProviderId.catalog("cohere")` names no
  selection and `Catalog.builtin` therefore drops Cohere's whole section
  (1,422 of 1,492 rows), so the conformance walk carries an explicit
  native-only key list that Phase 11 deletes and the spec asserts the key equals
  the name the wire reports instead. Cells:
  `spec/crig/providers/cohere/extension_spec.cr` (11 — the marker, the shared
  penalties, all five native options, the section partitioning, raw above the
  typed layer, the reserved-leaf walk, and the extras read from the built native
  reply upstream builds too, including the wrong-shape error). Three cells stay
  `missing` in **Phase 10**: both `…_goes_to_both_routes` cells and
  `the_native_section_goes_only_to_the_native_route` need the Compatibility API
  route this build has not landed yet. 27 ledger rows drained, ceiling
  1,037 → 1,010.
- **Phase 4, slice 22** — Venice's extension:
  `src/crig/providers/venice/extension.cr` — the marker
  (`Providers::Venice::Extension`, keyed by `Providers::Venice::PROVIDER_NAME`),
  `VeniceOptions`/`VeniceShared` over the one shared `*` section
  (`venice_parameters`, the block five parameter setters forward into, and a
  top-level `prompt_cache_key`), and `VeniceExtras` — the echoed block and the
  request's cost. **The reuse the plan predicted was real**: `WebSearchMode`,
  `VeniceParameters` and its nine setters, `VeniceParametersEcho`,
  `WebSearchCitation` and `Cost` all already carried these shapes, so nine of
  its declaration rows are re-pointed rather than written, and `Cost`'s reader
  gained the whole-number case (`"diem": 0`) Venice actually sends. Two shape
  differences are recorded, not changed: the port's echo groups its fields under
  `parameters` where upstream's is flat, and the citation/cost types default to
  empty/zero where upstream's are optional. Cells:
  `spec/crig/providers/venice/extension_spec.cr` (14 — the marker, the nine
  parameter cells, the top-level key, the reserved-leaf walk, the field-setter
  law with its accumulate-from-empty half, and the extras read from
  `venice/agent/completion_smoke`). One cell stays `missing` in **Phase 5** (the
  response door) and its streamed twin was already registered there. 36 ledger
  rows drained, ceiling 1,010 → 974.
- **Phase 4, slice 23** — Ollama's extension, the last one:
  `src/crig/providers/ollama/extension.cr` — the marker
  (`Providers::Ollama::Extension`, keyed by the `PROVIDER_NAME` the family
  already had), the shared `*` section (`keep_alive`, a kind over a duration
  string or a number of seconds, the port's way of stating upstream's untagged
  enum) and the native `"ollama.chat"` section (the nested `options` object of
  eight model parameters with `#empty?`, plus `logprobs`/`top_logprobs`), with
  `OllamaExtras` reading the daemon's own record fields — the model, the done
  reason, four durations, three token counters and the recursive `Logprob`
  (`bytes` as an integer array, `top_logprobs` holding its own kind). Its
  `/api/chat` wire now states `api("ollama.chat")`. **That wire is the only
  route this build has**, so four cells are registered rather than weakened:
  three in **Phase 10** (`keep_alive` on both routes, the native section skipped
  on `/v1`, and the model parameters joining the ones the mapped generation
  options write) and `raw_beats_typed` in **Phase 5** — its raw `num_ctx` lands
  inside `options` only once the wire states `RawAt::Split` — with their portable
  halves pinned in the spec. Cells:
  `spec/crig/providers/ollama/extension_spec.cr` (17 — the marker, the
  `keep_alive` native half, the eight parameters, the one-object law, both
  top-level knobs, the raw-top-level half, the reserved-leaf walk, the extras
  read from the record upstream builds, and the section partitioning). 37 ledger
  rows drained, ceiling 974 → 937.
- **Phase 3, slice 1** — `ProviderId`'s catalog variant:
  `src/crig/providers/registry/catalog_only.cr` (`CatalogOnly` +
  `CatalogOnly::ALL`: `aws_bedrock`, `vertexai`, `gemini-grpc`, `candle`,
  `voyageai`, each with its companion crate and credential flag), and
  `provider_id.cr`'s explicit `Kind::{Registered,CatalogOnly}` — `catalog`,
  `registered?`, `served_by`, a nilable `format`/`config`/`api_key_env`, and a
  `vendor`-only spelling that reads back. `ProviderRef.registered` refuses a
  catalog-only id with `SelectionError.unknown` (a reference names a preset), and
  `ProviderConfig.for` states the same gap on the other door. Ceiling
  1,687 → 1,684 (three rows: `func::catalog`, `func::is_registered`,
  `test::a_catalog_only_id_describes_itself_and_round_trips`).

- **Phase 5, slices 1–3** (2026-11-24) — the phase's mechanism, three commits:
  the **reply-extras door** (`Wire::Reply#api` from the descriptor,
  `CompletionResponse#api`/`#raw`, `#extras(provider, reader)` and
  `#extras_lossy`; nineteen registered cells drained in
  `spec/crig/completion/reply_extras_door_spec.cr`, ceiling 937 → 918); the
  **document mechanism** (`src/crig/wire/document.cr`'s
  `Reassemble`/`Unreassembled`/`Reassembling`, frame-typed and named by every
  wire, with `Driver.feed` handing every frame to it before the decoder and
  `Driver::Model` recording `opened.document || reassembler.finish`); and the
  **streamed half plus the first family rebuild** (`WireStreamed#step` and
  `Streamed#reply_document` feed and read it too, and
  `src/crig/providers/ollama/wire/chat_document.cr` rebuilds the `/api/chat`
  body, deleting that decoder's interim `native_record` — 7 cells).

- **Phase 5, slice 4** (2026-11-24) — **OpenAI Responses' document and the
  classifier both doors share**: `src/crig/providers/openai/responses_api/
  document.cr` (`ResponsesDocument`: the latest lifecycle event's response, a
  terminal final with the status its event names, an empty `output` filled from
  done items by index, fields beside a lifecycle `response` kept, a whole body
  as it stands) and `classifier.cr` (`ResponsesClassifier.route` for the shape
  alone — sentinel, bare `error`, a modeled frame, the unary body, the error
  envelope — and `classify` on top of it for the typed chunk the decoder folds).
  Two findings beyond the port: the document needs the shape door because a
  codex frame the decoder **repairs** (no envelope indices) is still part of the
  document, and upstream's classifier never typed-decodes at all; and
  `response.queued` is a lifecycle event upstream knows, so
  `ResponseChunkKind::ResponseQueued` landed and the decoder folds it as
  non-terminal. The Responses decoder's `@document`/`writer.raw` is deleted —
  that wire's document has one owner. 13 cells in
  `spec/crig/providers/openai/responses_api/document_spec.cr` (the eleven
  upstream `document/tests.rs` cells, a non-object frame, and the streamed raw
  through the HTTP transport), `spec/crig/providers/chatgpt_streamed_reply_spec.cr`
  strengthened to the verbatim terminal object (`raw` is now the provider's
  frame; the typed round trip drops an empty `annotations` list), and 16 ledger
  rows drained — the 12 Responses rows plus the three `wire/document.rs` rows the
  mechanism had left marked, ceiling 918 → 902.

- **Phase 5, slice 5** (2026-11-24) — **Cohere's native chat document**:
  `src/crig/providers/cohere/wire/chat_document.cr` is `ChatDocument`, the
  `/v2/chat` body a stream of events adds up to (upstream
  `cohere/streaming/document.rs`'s `ChatResponse`): `message-start` gives the id
  and the message skeleton minus an empty `tool_plan`, content parts, calls and
  citations land at their stated index and append their deltas (text joins,
  objects fold, other non-null values replace, a `null` only fills an absent
  key), `tool-plan-delta` appends to the plan, `message-end` states
  `finish_reason`/`usage`, a frame's `logprobs` join the reply's, and a whole
  reply is its document. The vocabulary the document needed is upstream's
  `KNOWN_EVENT_TYPES`: `citation-start`, `citation-end`, `tool-plan-delta` and
  `debug` joined the classifier's list (the wire already knew `tool-plan`), so a
  citation frame is no longer reported as an unmodeled payload; turning a
  citation into a text block's `citations` and a plan into the call it describes
  stays Phase 10's. Upstream `json_utils::Lenient::as_u64_lenient`'s integer read
  became `Crig::JSONUtils.lenient_u64` (used here and by the Responses document).
  Cells: `spec/crig/providers/cohere/wire/chat_document_spec.cr` (7 — the three
  upstream cells that rebuild a reply from a stream, the fold rule, the
  treatment of `logprobs`, an empty stream, and the streamed reply's raw through
  the wire). 4 ledger rows drained, ceiling 902 → 898.

- **Phase 5, slice 6** (2026-11-24) — **Anthropic's Messages document**:
  `src/crig/providers/anthropic/wire/messages_document.cr` is
  `MessagesDocument`, the `Message` a streamed Messages reply adds up to
  (upstream `anthropic/streaming/document.rs`): `message_start.message` is the
  skeleton, each block places at its index (padding a gap with `null`), text,
  thinking and signature deltas append, `input_json_delta` fragments settle into
  the block's `input` at its stop (an empty object when none streamed, the
  opened input when the bytes do not parse), a `citations_delta` joins the
  block's `citations`, any other delta merges as the decoder merges it,
  `message_delta` folds its fields and cumulative `usage` over the skeleton (a
  `null` erases nothing, a gateway's zero input erases nothing), a whole
  `message` frame is the document, and a failed or cut reply keeps the message
  so far. Two shared pieces made it possible: `MessagesEvent` now carries the
  frame as the provider sent it (`fields`, the port's `MessagesEvent::fields`),
  and `Crig::Operation::Completion.merge` landed as upstream's
  `operation::completion::merge` (a delta folds by appending strings and
  extending arrays). Two findings: the wire's typed `MessageStart#usage` is
  strict where upstream's is partial (a `message_start` that states only
  `input_tokens` is corrupt here — the ported cells state both counters), and a
  `fallback` content block crashed classification (`Content.from_json_value`
  raised `MessageError` for an unmodeled block), so `Content::Kind::Fallback`
  now keeps the block verbatim and the wire writes it as the unknown payload it
  is; upstream's mid-output-fallback refusal is registered in Phase 10. Cells:
  `spec/crig/providers/anthropic/wire/messages_document_spec.cr` (7 — the
  stream/unary rebuild, all five Messages dialects' raw parity through the wire,
  server tools + fallback + container with the extras read from both documents,
  the usage fold, the failed/cut reply, a whole frame, and a gateway that skips
  the block starts). 9 ledger rows drained (the document, its seven cells, and
  the shared `merge`), ceiling 898 → 889.

- **Phase 5, slice 7** (2026-11-24) — **Gemini's Interactions document**:
  `src/crig/providers/gemini/interactions_api/interactions_document.cr` is
  `InteractionsDocument`, the interaction resource a stream of Interactions
  events adds up to (upstream `interactions_api/streaming/document.rs`), its
  `steps` included — the part `interaction.completed` leaves out. A lifecycle
  event sets the resource's fields (a non-null value replaces, `null` only fills
  an absent one, an empty `steps` states nothing); `step.start` states a step; a
  `step.delta` opens the step its kind implies when no start did, extends a model
  output's last text item for `text`/`text_annotation_delta` and appends any other
  content delta as an item, extends a thought's last summary text, accumulates
  `arguments_delta` fragments (parsed into the call's `arguments` at `step.stop`),
  and merges anything else; the steps a completed interaction states win, a whole
  frame is the document as sent, and a reply that stated none is `null`. Two
  pieces came with it: **`InteractionsFrame.route`** is the frame vocabulary by
  **shape alone** — what the document reads, as upstream's never-decoding
  classifier does, so a delta kind the wire's typed vocabulary has not modeled
  (`text_annotation_delta`, Phase 9) is still recorded — and the decoder's
  interim `{usage, interaction, model_version}` record
  (`Interactions::Streaming::StreamingCompletionResponse`, a v0.43 leftover with
  no v0.44 counterpart) is **retired** for `Interaction#token_usage`, with both
  Interactions wires naming the document as their `reassembler`. Cells:
  `spec/crig/providers/gemini/interactions_api/interactions_document_spec.cr`
  (8 — the six upstream `document/tests.rs` cells, the streamed annotations the
  typed vocabulary cannot yet fold, and the streamed reply's `raw` through the
  wire equalling the unary reply's), with `interactions_decoder_spec.cr`'s
  document cell moved off the retired envelope. 8 ledger rows drained, ceiling
  889 → 881.

- **Phase 5, slice 8** (2026-11-24) — **Gemini's GenerateContent document**:
  `src/crig/providers/gemini/wire/generate_content_document.cr` is
  `GenerateContentDocument`, the `generateContent` body a stream of chunks adds
  up to (upstream `providers/gemini/streaming/document.rs`), shared by the REST,
  Vertex AI and gRPC wires. Candidates are kept by their index; their parts
  append, and a text part continues the text part before it while `thought`
  stays the same (its text appends, a signature joins it unless both carry one,
  its other fields replace); an empty text part with no signature carries
  nothing; a part holding only a signature joins the part before it or waits for
  the next one; `citationMetadata.citationSources` append, `promptFeedback` keeps
  its first value, and every other field keeps its last non-null one, a `null`
  only filling an absent field. It reads the frame by the wire's own vocabulary
  (`GenerateContentFrame.route`, returning the chunk as the provider stated it,
  as upstream's `GenerateContentChunk` is verbatim), so a part the typed body
  does not model is still recorded; `merge_part` lands beside it as upstream's
  joining rule. The decoder's interim record
  (`Gemini::Streaming::StreamingCompletionResponse`, a v0.43 leftover with no
  v0.44 counterpart) is **retired**: `eof` builds its `Finish` from the fields it
  kept, and the wire names the document as its `reassembler`. Cells:
  `spec/crig/providers/gemini/wire/generate_content_document_spec.cr` (9 — the
  eight upstream `document/tests.rs` cells and the streamed reply's `raw`
  through the wire equalling the unary reply's), with `usage_metadata_spec.cr`'s
  streamed cell and `decoded_identity_spec.cr`'s document cell moved off the
  retired record to the rebuilt body. 13 ledger rows drained, ceiling 881 → 868.

- **Phase 5, slice 9** (2026-11-25) — **the OpenAI Chat document**, the last
  family: `src/crig/providers/openai/wire/chat/document.cr` is `ChatDocument`, the
  `chat.completion` body a stream of chunks adds up to (upstream
  `openai/wire/chat/document.rs`), on every Chat dialect. Each choice's `delta`
  folds into its `message`: text fields append, tool calls merge by `index` with
  their `arguments` appended (a new id under a held index starts a call once that
  one is whole or the fragment names a tool; an index-less fragment joins the call
  stating its id, or continues the latest while it is opaque, incomplete or brings
  nothing new), `reasoning_details` merge as the decoder merges them (a text or
  summary continues the detail of its type and index), list fields append, and
  every other field keeps its last non-null value while a field that only ever
  arrived as `null` stays `null`. A whole `chat.completion` frame replaces its
  choices' messages, `object` is restated as the unary tag, `[DONE]`, the error
  envelope and unmodeled frames add nothing, and a bare-string reply has no
  document. It routes by shape alone (`ChatFrameShape.route`, the dialect's quirks
  deciding), as upstream's classifier never decodes a frame. That decoder's
  interim record (`Chat::StreamingCompletionResponse`, a v0.43 leftover with no
  v0.44 counterpart) is **retired**: `end_reply` builds its `Finish` from its own
  fields through the dialect's usage quirk. Cells:
  `spec/crig/providers/openai/wire/chat/document_spec.cr` (15 — the fourteen
  upstream `document/tests.rs` cells and the streamed reply's `raw` through the
  wire equalling the unary reply's), with the retired terminal-record spec
  re-pointed at the rebuilt body (`chat_streamed_document_spec.cr`, through
  `chat_stream`), the cassette parity cells, the thirteen per-provider
  "terminal record" cells and `doubleword_usage_spec.cr`'s streamed cell moved
  with them. 15 ledger rows drained, ceiling 868 → 853. With it, every in-tree
  Chat dialect streams the body it would have answered unary, and only Cohere's
  router is left of upstream's document set.

- **Phase 5, slice 10** (2026-11-25) — **Cohere's router**, the last document:
  `src/crig/providers/cohere/wire/routed_document.cr` is `RoutedDocument`
  (upstream `cohere/wire/document.rs`), which hands each frame to the reassembler
  of the API whose shape it has and answers with the native API's once a native
  frame arrived. `src/crig/providers/cohere/wire/frame_shape.cr` is the shape door
  (`FrameShape.of`, upstream `cohere/wire.rs::shape`): a `type` string or a
  `message` object is native, `choices` (and anything that is no JSON object) is
  Compatibility, and `{"id":…, "message":"…"}` is Cohere's error body, which
  neither reassembler takes. The Cohere chat wire names the router over the native
  `ChatDocument` and the OpenAI Chat `ChatDocument`. Cells:
  `spec/crig/providers/cohere/wire/routed_document_spec.cr` (4 — a native stream
  rebuilt, a Compatibility stream rebuilt as the `chat.completion` body, the
  native document winning once a native frame arrived, and the error
  body/sentinel/empty stream recording nothing). 1 ledger row drained, ceiling
  853 → 852. **Every document upstream has is now rebuilt in the port**, and the
  phase turns to its second half: the one `raw` shape, `test_utils/raw_parity`,
  the serde wall and the driver's one-step fold.

- **Phase 5, slice 11** (2026-11-25) — **the one `raw` shape, and
  `test_utils/raw_parity`**: `spec/support/raw_parity.cr` is the whole-document
  harness (upstream `test_utils/raw_parity.rs`) — `comparable` drops the empties,
  the minted keys at any depth and each recorded JSON pointer; `raw_pair` drives
  one wire over the unary body one recording states and the frames another states
  (framed by the recording's content type through
  `Crig::HttpClient::Framing#split`, read through the port's `Crig::Cassette`
  instead of upstream's hand-rolled YAML reader); `assert_parity` compares them.
  `spec/crig/raw_parity_spec.cr` ports upstream's table: **92 recorded pairs, one
  cell each**, across OpenAI Chat and Responses, OpenRouter, Perplexity, DeepSeek,
  Doubleword, llama.cpp, Groq, Mistral, Venice, xAI, Anthropic, Gemini and
  Ollama's native route, plus the Gemini Interactions pair in the recorded event
  grammar and the corpus walk that fails when a turn was answered both ways with
  no row. Five pairs whose wire the port does not serve yet are registered with
  their phase (Cohere's Compatibility route, Ollama as an OpenAI-shaped selection,
  Copilot's wire) and bedrock's pair is `CHECKED_ELSEWHERE`. One real bug came out
  of it: xAI streams `response.reasoning_summary_text.done`, which states `text`
  where the port's chunk type required `delta`, so `SummaryTextDoneChunk` now
  names that shape. 7 ledger rows drained, ceiling 852 → 845.

- **Phase 5, slice 12** (2026-11-25) — **the nine streamed-extras parity cells**:
  each folds one turn both ways — its recorded unary reply and its recorded event
  stream — and asserts the two replies' typed extras are equal (DeepSeek's cache
  counters, Groq's `x_groq` and timings, llama.cpp's timing counts, Mistral's
  details, Venice's cost, OpenRouter's provider/cost/native reason, Perplexity's
  eighteen citations, OpenAI's route-keyed fingerprint and token details, and
  xAI's built pair). The harness gained upstream `test_utils/provider_extensions`'
  stream helpers (`extension_recorded_stream`, `extension_reply`,
  `extension_streamed_reply`, `extension_chat_stream`). **Two bugs fell out, both
  invisible to document parity** because it builds the route wire's inner wires
  directly: `OpenAiWire` — the route-dispatching wire, upstream's
  `OpenAiReassembler` — named `Unreassembled`, so every reply folded through
  `OpenAIConfig#completion` (the provider clients' path) carried no document at
  all; and `Streamed#current_reply` never carried `Reply#api`, so a streamed
  reply had no route and route-keyed extras read the wrong half. Both fixed here.
  9 ledger rows drained, ceiling 845 → 836.

- **Phase 5, slice 13** (2026-11-25) — **the driver's one-step fold**: the interim
  decoder-record channel is retired (`Wire::Out#raw` and `Wire::Shared#raw` are
  deleted; `Driver.settle` records the reply it is handed; `WireStreamed`'s
  document is one rule — the transport's body, else the wire's reassembler), and
  the document is recorded when the reply **ends** (`Streamed#capture_document` on
  the finished, cut and failed paths), which is upstream's one EOF rule: a stream
  the caller stopped polling carries none, a cut one carries what arrived. Cells:
  `spec/crig/driver/streamed_document_spec.cr` (2, over an echo wire whose
  reassembler stands in for upstream's `EchoDocument`), with the four cells that
  pinned the retired channel re-pointed. One finding: the JEV wire's cell drove a
  whole-body reply through a transport that stated no document — a real HTTP reply
  always states its body. 2 ledger rows drained, ceiling 836 → 834;
  `a_malformed_tool_input_is_kept_with_its_raw_text` is re-registered in Phase 6,
  which owns `ToolFunction#invalid_arguments`.

- **Phase 5, slice 14** (2026-11-25) — **the serde wall**:
  `spec/support/serde_wall.cr`, `spec/crig/serde_wall_spec.cr` and
  `spec/serde_policy_allowlist.txt` guard raw and typed JSON reads in streaming,
  decoder, classifier, frame-shape and projection modules plus helpers naming
  the wire machinery. Seven cells cover scan floors, unlisted/partly listed
  reads, typed reads and one-line bodies, malformed justifications and stale
  entries; 128 justified patterns cover the shipped sites. The draft's silent
  read-error skip, missing stale assertion and unscanned typed reads are fixed.
  Three scanner rows moved divergence → ported; five remaining triage/WARN guard
  rows moved divergence → missing, with their work registered in Phase 5.
  Four Rust-specific module/cfg scanner cells remain documented divergences.
  The current ledger totals are **3,057 ported / 170 intentional divergences /
  839 missing** over 4,066 rows (older summary totals had lagged by 55 ported
  rows); the untriaged-marker ceiling stays **834** because the five restored
  work items have already been triaged. The four gates passed: format, lint
  (603 files), test (4,742 examples), inventory (4,066 rows). Loopback fixture
  servers require a test run outside the restricted sandbox.

- **Phase 5, slice 15** (2026-11-25) — **the triage/WARN guards**:
  `spec/support/driver_adoption.cr` and nine specs in
  `spec/crig/driver_adoption_spec.cr` port the five remaining source-guard rows.
  The walk reuses `SerdeWall.shipped_sources`; the triage guard recognizes wire
  event constructors, enum variants and kind decisions on typed/classified
  values. Classifier exemptions do not exempt raw reads, and foreign adapters
  inherit no basename exemption. The WARN guard checks whole syntax trees,
  including interpolation, named fields, multiline blocks and percent-p
  formatting; inspection and JSON dumps fail, kind/class inspection stays
  structural. Crystal's public syntax parser handles comments and literal
  delimiters; a conservative fallback rejects generated WARN bodies or triage
  sites hidden in macro literals. This is a source tripwire, without typechecking
  or macro expansion. The macro-hiding regression was red before its fix.
  No production code changed. Five rows drained, missing 839 → 834; the
  untriaged-marker ceiling stays 834 because all five were already triaged.
  Four gates passed (603 linted files, 4,751 examples, 4,066 inventory rows);
  `crystal build --no-codegen src/crig.cr` passed too.

- **Phase 5, slice 16** (2026-11-25) — **the out-of-tree decoder**:
  the two original `tests/out_of_tree_decoder.rs` cells now live in
  `spec/crig/driver/out_of_tree_decoder_spec.cr` with a vendor-owned frame,
  public-writer-only decoder, independent reassembler and transport reporting no
  document (`spec/support/out_of_tree_wire.cr`). Interleaved calls retain late
  ids, names, parsed arguments and close order; the exact vendor document keeps
  raw argument strings on unary and streamed paths. The document assertion was
  red with `Unreassembled`, green after attaching `VendorDocument`; the existing
  generic echo fixture was not duplicated. One row drained. Two adoption guards
  were explicitly triaged into Phase 6, still `missing`: runtime history is
  built by `AgentRun#assistant_msg` / streamed choice assembly without Origin,
  and Responses' history reads `text.additional_params` without a replay door.
  All stand-ins and required specs are registered in Phase 6. Ceiling 834 → 831,
  missing 834 → 833. Four gates green (603 linted files, 4,753 examples,
  4,066 inventory rows); `crystal build --no-codegen src/crig.cr` green.
  **Next: Ollama split mapping**, then Phase 6.

- **Phase 5, slice 17** (2026-11-25) — **Ollama split raw placement**:
  `Wire::Chat#encode` now uses `FinalBody.request_params` / `RawAt.split` with
  the pinned seven endpoint keys, raw tools appended, upper-layer validation
  and output-schema deferral. The original `raw_beats_typed` cell now drives
  the actual wire; five `wire/raw_placement_spec.cr` cells cover the native
  body and reuse. Two real shared-merge ownership bugs were red before their
  fixes: `raw_layer` removed tools from the request, and nested upper merges
  overwrote its typed provider options. Incoming JSON values are now cloned,
  and raw extraction works on a duplicated map. Legacy base/history encoding
  is reused without raw placement; its retirement is registered in Phase 10.
  Four rows drained, missing 833 → 829, ceiling 831 → 827. A phase-close sweep
  found **57 other rows still assigned to Phase 5**, so reconciliation is next;
  the phase stays open instead of treating the old queue's last-item claim as
  proof of completion. Four gates green: format, lint (603 files), test (4,758
  examples), inventory (4,066 rows); no-codegen build green too.

- **Phase 5, slice 18** (2026-11-26) — **ledger reconciliation and phase
  closure**: the dated audit `plans/inventory/v44_phase5_reconciliation.tsv`
  records all 58 reviewed rows' exact upstream IDs, stand-in, required specs
  and unmet assertion. One final-value case already works: a new id without a
  new tool name continues incomplete arguments; its original assertion is now
  in `spec/crig/operation/fragment_reconciliation_spec.cr`. The other **56 remain
  missing** (20 explicitly owned by Phase 6, 36 by Phase 7), with concrete work
  items registered in both phases. Similar names were not equivalents: current
  drafts reserve some positions on first data, do not carry native/citation
  lifecycles, have unnamed tool starts and emit arguments only at close.
  The broader close sweep found Copilot's differently-worded stream-extras
  registration too. Its original recorded test was red on an omitted
  reasoning_tokens field; the pin's serde(default) zero now applies, and the
  filter assertion passes without changing the recording. Missing 829 → 827;
  untriaged markers 827 → 769 (56 reassignments are triage, not completed ports). **Phase 5 is
  complete; Phase 6's native foundations are next.** Four gates green: format,
  lint (603 files), test (4,760 examples), inventory (4,066 rows); no-codegen
  build green too.

**What the 2026-11-23 session did** (`git log --oneline` has the detail):

- re-pinned to v0.44.0 and opened [plans/v44.md](./v44.md) (17 phases), with the
  369-row path triage and the 6,097-row per-declaration drift;
- re-based the ledger (4,082 → 4,066; 2,319 untouched, 9 moved, 1,754 v0.43 ids
  dropped with their record in `v44_delta_symbols.tsv`, 1,738 registered
  `missing`), regenerated the manifests (2,688 API items, 1,378 tests) and moved
  the triage ratchet 0 → 1,738;
- fixed the corpus the pin deleted: 16 upstream cassettes now live in
  `spec/cassettes/` and `Crig::Cassette` resolves local-copy-first;
- triaged all 20 deleted upstream test suites (fixture moves by #2713/#2720 — no
  behavior lost) and re-pointed the verify door;
- **Phase 1, slice 1** — `Crig::Completion::Cost` + `Usage#cost` with v0.44's sum
  rules (`src/crig/completion/{cost,usage}.cr`);
- **Phase 1, slice 2** — the vector-search surface (#2683): `additional_params`
  gone, `VectorStoreError::SamplesOutOfRange`;
- **Phase 1, slice 3** — media constructors name their encoding (#2685):
  `audio_base64`, `document_text`, new `document_base64`;
- **Phase 1, slice 4** — the typed tool name (#2689):
  `Crig::Completion::ToolName` in `src/crig/completion/tool_name.cr`, refusing an
  empty name at construction *and* on decode, carried by `ToolDefinition#name`;
- **Phase 1, slice 5** — the `#[non_exhaustive]` guard (#2735):
  `spec/crig/completion/non_exhaustive_guard_spec.cr` walks every enum the release
  marks as growing (`FinishReason`, `BodyRewrite`; `StopReason` lands in Phase 6),
  and each type's doc comment names the exhaustive cases that guard it — Crystal
  forbids an `else` on an exhaustive case, so the compiler is the guard;
- **Phase 1, slice 6** — the streamed vocabulary reads back on its own (#2723):
  `StreamEvent`, `Part` and `Item(StreamEvent)` decode from their serialized form,
  and `Transcript.parse_prefix` reads through the type instead of the private
  `parse_item`/`parse_event` mirror, which is deleted;
- **Phase 2, slice 1** — the typed generation options (#2750):
  `Crig::Completion::Options::GenerationOptions` plus its six enums and
  `UnsupportedOption` (`src/crig/completion/options/`), carried by
  `ProviderError.unsupported_option`/`EncodeError.unsupported`; ceiling
  1,729 → 1,704;
- **Phase 2, slice 2** — the option mapping vocabulary: `Options::{OptionFields,
  Mapping, OptionMap}` + `GenerationOptions#fields`; ceiling 1,704 → 1,698;
- **Phase 2, slice 3** — the `map_options` door: `Options::Mapper`, a
  completion-only marker whose `abstract def` fails an includer that does not
  answer, included by all nine completion wires, with a compile-time walk that
  fails the build for a completion wire that skipped it;
- **Phase 2, slice 4** — the request carries the options:
  `CompletionRequest#options` + `#options(value)`, on the wire only when not
  default (so a request that sets none is unchanged); ceiling 1,698 → 1,697;
- **Phase 2, slice 5** — the one merge: `Options::{FinalBody, BaseInput, RawAt}`
  + `Merge` — `FinalBody.request_params` the only builder (a private
  `initialize`), the precedence base → mapped options → `additional_params`, each
  refusal under the request's policy, `Merge.param` the sanctioned pre-encode
  reader; ceiling 1,697 → 1,683;
- **Phase 2, slice 6** — the pre-encode option check:
  `Wire::Operation#prepare` + `Operation::Completion#prepare` running
  `Merge.check` in the driver beside `validate`, so a refused option reaches no
  encoder in either mode; ceiling 1,683 → 1,682;
- **Phase 2, slice 7** — the `option_matrix` golden: nine completion wires ×
  eight options, each set alone, against `Merge`/`Push`/`Omit`/`Refuse` cells —
  all `Refuse` until a provider phase maps the option, with a fake row proving the
  comparing cells;
- **Phase 2, slice 8** — §12.1's Anthropic caching deletion: the
  automatic-caching knobs, their stored fields, their params and the
  typed-versus-raw TTL conflict are gone; `with_prompt_caching`,
  `with_static_prefix_cache_ttl` and `CacheTtl` stay, and a raw top-level marker
  is now the only top-level marker. Five Anthropic caching cells moved `ported` →
  `missing` (upstream drives them through `cache(Short/Long)`), so the ceiling
  **rose** 1,682 → 1,687 with that record in the same commit, and they are
  registered in Phase 10;
- wrote the re-pin procedure down (this file + `AGENTS.md` + `docs/resuming.md`)
  and Phase 3's four-slice order into [plans/v44.md](./v44.md).

**The next work item, in order:**

1. **Phase 4 is closed and Phase 5 is next** — one raw shape: the reassembler and
   the driver's one-step fold. **Twenty-nine registered rows already wait there**
   (fifteen `ReplyExtras` door cells plus thirteen streamed/`raw` parity cells —
   Ollama's `raw_beats_typed` among them, which needs that phase's
   `RawAt::Split`), and landing it drains them together; every one has its
   portable half ported already. Sizes and shapes were measured on 2026-11-24 (rows in
   `plans/inventory/rust_port_inventory.tsv` under each provider's
   `extension.rs`, lines from the pin); each is **one commit**:

   | # | provider | rows (decls / cells) | `extension.rs` + `tests.rs` | sections it keys | what the port already has |
   | --- | --- | --- | --- | --- | --- |

   Then **§12.3: delete the three provider setters a typed body option replaces**
   (Phase 4's last checklist item, no rows of its own — it retires port surface).

   **The slice recipe, proven over all twenty-one** (Groq's through Ollama's,
   each one commit):
   - **sweep first** — `chiasmus_search` over the provider's tree, then `rg` every
     ledger name. Eleven of Gemini's declarations and 37 of OpenRouter's were
     already ported under another name; a hit means reuse (re-point the row) or
     retire the stand-in, never a second implementation.
   - **an `extension.cr` file** the guard exempts by path, types nested in its
     `module Extension` when a name would collide with the family's own (Gemini,
     and the raw reply views everywhere); `PROVIDER` read from the family's
     `PROVIDER_NAME` or the dialect's `.name` — **never** a `NAME = "value"`
     literal, which Guarantee 4's walk reads as a model id (add `PROVIDER_NAME`
     to the family when it is missing; several were).
   - **one API string per route, spelled where it is read** — in the extras'
     guard and in each wire's `Descriptor#api` — with a cell pinning them
     together. A cell then proves each route reads only its own section.
   - **cells through the harness** (`spec/support/provider_extensions.cr`):
     `extension_body` for what the provider layer writes, `extension_encoded_body`
     for what the wire itself encodes, `extension_recorded_reply` for a recorded
     reply, `extension_assert_no_reserved_leaf` for the reserved-leaf walk.
   - **the judgement rule**: a cell whose assertion is about what a *wire* does (a
     mapped option, a body default, `agent` replacing `model`, `continues_stored`,
     a resume, the response's `ReplyExtras` door, a stream's `raw` parity) stays
     `missing` and is registered in that wire's phase — **Phase 5 for the door and
     the streamed parity, the provider's own wire phase for the rest** — while the
     half that is the provider layer's is ported under its own name and named in
     the plan as the cell that must stay green. Every deferral costs 2–3 rows;
     budget for it rather than weakening an assertion.
   - **one line in `EXTENSION_WALK`** (with the API its extras read) and one in
     the walk's macro list; the ledger rows flip to `ported` with the cell named,
     the marker ceiling in `spec/crig/ledger_triage_spec.cr` falls by exactly the
     rows drained, and `plans/v44.md` + `plans/parity/v44-active.md` + this file's
     **Where we are** block are refreshed in the same commit.
2. **Then Phase 5** (one `raw` shape: the reassembler and the driver's one-step
   fold) — **twenty-five registered rows already wait there**, and landing it
   drains them all at once: fifteen `ReplyExtras` door cells (Anthropic, Azure,
   Copilot ×2, DeepSeek, MiniMax ×2, Moonshot ×2, Perplexity, Together, xAI ×2,
   Xiaomi MiMo ×2 — `reply.extras::<X>()` and the other-provider `None` checks) and
   ten streamed/`raw` parity cells (the nine `extras_read_alike` ones plus
   Copilot's recorded stream). Every one has its portable half ported already, so
   this phase lands the door and flips rows rather than writing new views.
   Then Phase 6 (history replay, provenance, citations). **Nothing in Phases 7–14
   starts before Phase 6 is green** — the `TYPED_OPTIONS` stack is cumulative.
3. **Registered elsewhere, do not start them here:** the agent half of #2723
   (Phase 7), §12.1's Chat/OpenRouter caching knobs (Phase 11), Anthropic's
   `top_level_cache_control` and the two extension cells Phase 4 could not pin —
   the history container and the mapped-effort merge (Phase 10), Gemini's six
   wire-shaped cells (Phase 9), Moonshot's mapped-thinking cell (Phase 11), the
   rest of `ToolName` (Phase 12), Cohere/Ollama registering as OpenAI-shaped
   selections so their catalog tables join (Phase 11), #2691's Bedrock/Vertex
   halves (Phase 15), and the nine streamed-extras parity cells plus the ten
   `ReplyExtras` door cells (Phase 5).

**Before changing code after a reset**, confirm the baseline:

```bash
make format && CRYSTAL_CACHE_DIR=/private/tmp/crig-gate-cache make lint test
make inventory
# 603 files, 0 failures; 4,742 examples, 0 failures; 4,066 items, 0 stale
```

**Four traps to keep in view.**

- **Provider phases (7–14) are blocked until Phases 2–6 land.** The upstream
  `TYPED_OPTIONS` stack is cumulative; a wire ported early is ported twice.
  Phases 1–4 are done, so the stack is at Phase 5 (the one raw shape) — and every wire's `map_options` still answers
  `Refuse` until its own provider phase replaces them, which is what the
  `option_matrix` golden records.
- **Phase 4's extensions compose, so the order is not free.** Anthropic's
  `MessagesStop` blocks Z.AI's and Minimax's Messages routes (both are landed and
  read it), and OpenAI's `options.rs` (the mapping half of its wire) goes with
  OpenAI's provider phase. Both are registered in `plans/v44.md`'s measured order.
  Groq's, llama.cpp's and OpenAI's extensions are the template: `extension.cr` (a
  path the guard exempts), cells through the provider's own wire, one line in
  `EXTENSION_WALK` and one in the walk's macro list — with
  `spec/support/provider_extensions.cr` supplying the
  body/recorded-reply/reserved-leaf harness.
- **The 937 `missing` rows are the drain, not a verdict.** Most are discovery
  renames — v0.44 turned free functions into inherent methods, split modules and
  reorganized the test suites — so each phase starts by re-pointing rows at the
  cell that already carries the behavior. The ceiling in
  `spec/crig/ledger_triage_spec.cr` (937) only falls, lowered in the same
  commit that drains rows.
- **Do not "fix" a red gate by widening a ratchet**, bulk-marking rows, or
  appending to the ledger across versions. `plans/parity.md`'s *Re-pinning
  upstream* section records what each of those cost.

#### Superseded: the v0.43.0 closure record

**Where we were, in one sentence.** **The v0.43.0 port is complete and released
as `0.43.0`**: every provider wire, the effect bus and the serve layer are
driven by the v0.43 `Wire` model, and **Phase 13 closed the port on 2026-11-21**
— its corpus is adopted, **no ledger row is `missing`**, and the four gates plus
the adversarial parity script are green against `rig-core` v0.43.0. **3,519 of
3,721 ledger rows are `ported`; 0 are `missing`, 0 are `partial` and 202 are
documented divergences** — every row states either the behaviour it carries or
the divergence it records (the `partial` bucket was decided row by row on
2026-11-22: 30 were behaviour already ported under another name, 31 are Rust
devices with no Crystal counterpart).

**Every v0.43.0 checklist item is closed** (2026-11-22): `plans/v43.md` has no
open box; the two client-collapse items its first draft carried name symbols the
pin does not have (`trait Provider`, `trait Has*`, `BoxedHttpClient`) and now
live in [plans/next-target.md](./next-target.md), which starts the next re-base.

**Phase 13 closed its reconciliation** (2026-11-22): the discovery reads every
test attribute form (any `#[path::test]`, `async fn`), and the **361** ids it
exposes now have ledger rows — all `ported`, with the eight websocket
session-turn cells written to back the only cluster that lacked coverage. The
ledger is **3,880 ported / 0 missing / 0 partial / 202 divergences**, the
manifests are 4,082 items and 1,615 tests, and `scripts/ensure_parity_plan.sh`
validates all three. **Every v0.43.0 checklist item is closed.**

**Phase 3 is re-based and its applicable half is closed** (2026-11-22): the
two checklist items that named `Provider`/`Has*`/`BoxedHttpClient` describe a
newer upstream than the pin (`vendor/rig` has none of those symbols), so they
moved to a "not v0.43.0 parity" section at the end of `plans/v43.md`; the pin's
own client delta (the seven deleted capability-client files, the per-family
`client/*.rs` modules and `macros.rs`) is ported and ledgered, and its
configuration-preservation and per-family construction claims are pinned by
`spec/crig/client/capability_family_spec.cr` (eight cells: completion,
embeddings, rerank, image, audio, transcription, model listing, and a
transport swap). **The only applicable open item left is Phase 13's
reconciliation of the 361 test ids the async-cell discovery exposes.**

**The Gemini ledger's unsupported evidence is corrected** (2026-11-20, docs):
31 rows cited `src/crig/providers/gemini.cr`, a file that only requires the
family's modules and defines `PROVIDER_NAME`/`API_KEY_ENV`/`ISSUER` — so their
evidence named no implementation. Each is re-pointed at the file that holds the
behavior (or the spec that covers it), with the port's own name where it differs
(`as_wire_str` → `#to_wire`, `map_google_finish_reason` →
`Gemini.normalize_finish_reason`, `tool_parameters_to_schema` → `Schema.try_from`
+ `Tool.from_tool_definitions`), and two are **demoted to `missing`** because the
behavior does not exist: `interactions_api/mod.rs::enum::Step` and its
`struct::ArgumentsDelta`. The port's Interactions surface still speaks the older
`content.*`/`interaction.start|complete` events, so the step protocol
(`step.start|delta|stop`, model-output/function-call/thought items) is the first
piece of the Interactions wire slice — which is why that slice is larger than
the seven rows it was registered with.

**Phase 8 landed** — `src/crig/providers/gemini/caching/model_caching.cr`
(`Model#caching(book)`: the same wire over `Caching::Transport(T)`, carrying the
model's transport, the wire's provider configuration, the book and the wire's
`thought_replay`) with 4 cells, and the `CachedContentClient` retirement (112
lines and its client door deleted; the 14 lifecycle cells re-pointed at the
`cachedContents` wire's verbs, with every asserted value unchanged). Two ledger
rows moved to `ported` (`client/gemini_caching.rs`'s `func::caching` and
`method::Model.caching`). The caching transport's cells moved their harness to
`spec/support/gemini_caching_harness.cr`, because the second consumer is the
wrapping cell.

**The Gemini GenerateContent wire landed before it** — 8 ledger rows
(`GenerateContent`, `GenerateContent.new`, `GenerateContentResponse`,
`GenerateContentDecoder`, `StreamingCompletionResponse`, `HarmCategory`,
`HarmProbability`, plus `client/gemini.rs::completion`), coverage
`spec/crig/providers/gemini/wire/generate_content_spec.cr` (9 cells),
`generate_content_decoder_spec.cr` (30), `generate_content_projection_spec.cr`
(5) and `generate_content_frame_spec.cr` (4). It is a replace, not an add:
`CompletionModel#completion`/`#stream` drive `Driver::Model`, and the slice
deleted `to_completion_response`, `no_candidate_error`,
`parse_streaming_choices`, `append_stream_part`, the streaming
`tool_protocol_finish_reason_error`, `StreamGenerateContentResponse` and
`PartialUsage`. It also corrected two landed guesses: the frame module's
synthetic `Kind`/`merge`/`held?` shrank to the two facts upstream states, and a
`responseId` plus other fields frame is `Unknown` (`ResponseIdOnly` denies
unknown fields).

**Phase 13 closed the port** — the eight remaining upstream corpus rows landed
(2026-11-21): seven of `tests/pull_protocol.rs` are
`spec/crig/serve/pull_protocol_spec.cr` (7 cells, in the port's direct-call
model), and `websocket_off_runtime`'s remaining cancelled-read cell is a recorded
`intentional_divergence` (Crystal has no future to drop, so the frame-loss state
cannot arise; the peer channel's buffer is asserted instead). The seventh cell
**found a gap**: a streamed reply that ended without a terminal record ended
silently through a layer, where upstream reports `stream_truncated()`; `LayerStream`
now runs the verdict on the folded truncation, raises it once, and marks itself
ended (upstream's `.fuse()`). The version is `0.43.0`, the changelog records the
port, and the ledger counts are 3,519 `ported` / 0 `missing` / 0 `partial` / 202
divergences.

**Phase 9 closed** — the OpenAI route-dispatching wire landed (2026-11-21, all 25
rows): `src/crig/providers/openai/wire/route/open_ai_wire.cr` (one completion
wire over the chat/Responses choice: the route is the configuration's override,
else the dialect's `model_route` hook, else its static default, and every option
setter no-ops on the route it does not belong to), `open_ai_event.cr` (the union
event) and `open_ai_decoder.cr` (the adapter that narrows a union event to the
route's own state machine; both routes already decode into the same `Out`, so a
cross-route event answers `Flow::More` without writing), plus
`wire/dialect_hooks.cr` (`DialectHooks` in `Quirks#hooks`: `default_endpoint`,
`model_route`, `CompletionEnvelope`, `ModalityEnvelope`),
`OpenAIConfig#completion` returning the route-dispatching wire,
`#completion_headers`/`#apply_modality_envelope` (the latter used by all seven
modality wires) and Copilot's dialect registering all four hooks
(`Dialects::COPILOT_HOOKS`), so its editor envelope, per-model route and
token-derived host are no longer its client's. Coverage:
`spec/crig/providers/openai/wire/route_spec.cr` (13 cells — upstream's ten
`wire/route/tests.rs` cells plus route selection, storage and the modality
envelope) and `route_decoder_spec.cr` (6).

**Start with** whatever the next release's delta triage registers: the v0.43.0
port is closed, so there is no queue item left in this plan's phases. The
`partial` bucket is empty (every row was decided on 2026-11-22; each now states
the mechanism it uses or the divergence it records), and Phase 3's client
collapse and Phase 1's data-shape items are post-v0.43 work, not port gaps.

**`plans/v43.md`'s checkboxes were reconciled against the code (2026-11-22):**
35 were unticked although the plan calls most of their phases complete. **26 are
now ticked** after checking what they name or landing the missing piece: 13
umbrella parents whose children were all landed, six single items with concrete
artifacts (provider clients own their transport, the driver's identity
stamping, the `CachedContentClient` retirement, the erased-handler runtime, the
attempt endings, the call's span in streamed openings), Phase 2's
wire-boundary-independence spec (`spec/crig/wire/decoded_identity_spec.cr`, 4
cells), Phase 4's and Phase 6's/Phase 11's modality spans
(`spec/crig/telemetry/modality_spans_spec.cr`, 3 cells), Phase 6's projector
parent (the shared `EmbeddingProjection` for all eight embedding wires, 6
cells), Phase 9's provider-removal record, and Phase 13's boilerplate drain.
**9 remain open, in three workstreams**:
1. **The Responses pre-wire fold** (Phase 1's stream-vocabulary child, Phase 1's
   parent and Phase 9's legacy-fold row are the same slice): move
   `ResponsesCompletionModel#completion`/`#stream` and `completion_from_sse` onto
   `OpenAI::Responses`, delete `parse_streaming_choices`, and re-point the ten
   spec files that call it (listed in `plans/v43.md`). **Attempted 2026-11-22 and
   reverted, with the findings that make it a session of its own** — the
   migration compiles and 8 of the 10 files re-point mechanically to a
   wire-driven fold, but the remaining cells need per-cell decisions:
   - four `streaming_restatement_spec` fixtures end without
     `response.completed` (the item-identity cells never needed one), which the
     wire reports as truncation — each needs a terminal appended;
   - `responses_phase_slot_spec`'s "phase when only the terminal restates the
     item" and `responses_streaming_citations_spec`'s snapshot-only cell assert
     the *legacy* fold's shape (one joined text block), while the wire publishes
     one part per snapshot content part, as the unary reply does;
   - `openai_spec`'s Responses-streaming cell **diagnosed 2026-11-22**: the
     truncation was a fixture artifact, not the wire. Driving that exact body
     through `HttpClient::SseFramer` yields **7 of the 8 events** and leaves
     **336 bytes pending** — the heredoc's last `data:` line has no terminating
     blank line, so `response.completed` never dispatches (the same Crystal
     heredoc trap that made Cohere's two SSE fixtures look truncated). With the
     blank line added the reply folds; the migration can proceed. The same
     attempt then exposed **two real gaps the fold deletion depends on**:
     (a) `WireChoices` surfaces no per-fragment `tool_call_delta` — the v0.43
     `Out` holds a call's fragments and emits one `Arguments` event when the part
     closes, so `openai_spec`'s "3 deltas" cell must assert the wire's shape (the
     call arrives whole) or `WireChoices` must synthesize fragments; and
     (b) the Responses decoder publishes an `output_item.added` snapshot's text
     immediately, so a message stated by `added` plus deltas arrives as two text
     parts where the legacy fold produced one — a decoder-side dedupe question,
     not a spec rename.
   **Nothing changed in the tree**: the migration was reverted rather than
   committed half-working, so the legacy fold is still the only path and the
   gates stay green.
2. **Phase 3's client collapse** (five boxes): `Provider` + `Has*`, the erased
   transport default, per-provider configuration preservation, the conformance
   specs, and the env-reader adoption (every configuration still reads `ENV`
   directly instead of `Client.required_env_var`/`optional_env_var`, whose
   not-valid-Unicode refusal those helpers own).
3. **Phase 13's test-manifest reconciliation**: the generator/check sees only a
   bare `#[test]` + plain `fn`, so `#[tokio::test]` cells are invisible (4 of 31
   in `driver/tests.rs`). Teaching it to see them is one change, but the
   port-inventory gate then demands a ledger row for each — **361** test ids
   have none, so discovery and reconciliation must land together. The refresh's
   curation-loss defect is already fixed (`ParityInventory.existing_rows`).

**The Gemini Interactions wire landed** (2026-11-21, all 21 rows) —
`src/crig/providers/gemini/interactions_api/`:
`step.cr` (`Step`, `output_contents`, `from_message`/`split`),
`content_delta.cr` (`ContentDelta`, 19 variants reusing the `Content` payloads,
including `ArgumentsDelta`), `interaction_sse_event.cr` (the step vocabulary),
`interactions_event.cr` (`Sse` | `Whole`), `interactions_frame.cr` (the
classifier: `classify_or_untagged` + the whole-resource markers, so only an
untagged frame falls back and a tagged frame that fails its decode stays
corrupt), `interactions_decoder.cr` (one fold for a resource and a stream) and
`interactions_wire.cr` (`Interactions`, `InteractionResume` + `after_event`),
with `GeminiConfig#interactions/#interaction/#interaction_resumed` and the same
three `Client` doors. **Retired**: the `content.*`/`interaction.start|complete`
vocabulary and its SSE reader, `InteractionsClient` and
`InteractionsCompletionModel` (whose "Interaction contained no outputs" error
was a port invention: upstream folds an empty resource to an empty reply, and
the cell now pins that). Coverage:
`spec/crig/providers/gemini/interactions_api/interactions_decoder_spec.cr` (19
cells) and `interactions_wire_spec.cr` (6), plus the re-pointed main-spec,
credential-redaction and examples cells.

**Then the code slices, in this order** (sizes are ledger rows):

1. **Phase 9's last wire — landed 2026-11-21** (25 ledger rows): the OpenAI
   route-dispatching wire (`providers/openai/wire/route.rs` + its 10 cells, 22
   rows) with the dialect hooks (3 rows). See [Pick up here](#pick-up-here-next-session).
2. **Phase 13's corpus adoption and release gate**, then Phase 3's client collapse
   (which carries the env-reader adoption) and Phase 1's data-shape items.

**Do not redo these** — each is landed and green: the bus's DTOs, the key grammar
and the row algebra, the erased model (`Driver::DynModel` is a *box of calls*, not
a class hierarchy), the driver's observation seam, both registry doors, the serve
values and interface (`Dispatch`, `Reply`, `Observe`, `Serve`/`Handler`/
`ErasedHandler`), the layer vocabulary, the dispatch scopes, all five adapters,
liveness and the managed contract, the observation publication, the deferred
answer, the completion writer, and Gemini's GenerateContent and embedding wires
(both replace not add: the legacy parsers are deleted, so do not reintroduce a
`to_completion_response` or a `parse_streaming_choices`). Two divergences are on
record and correct:
`Serve#serve` answers a `Reply` directly (no futures, so `HandlerFuture` is a
detached call) and relaying is a completion's (`DynModel#relay`). Where upstream
*drops* a value, the port states a scope whose `ensure` runs the same close
(`Reply#consume`, `Serve.answer`) — that is a mechanism difference, not a
behavior one.

**Confirm the baseline first**: the gates must report **599 linted files, 0
failures**, **4,742 examples, 0 failures**, and **4,066 ledger items, 0 stale**
(the triage ceiling at 769) — run them with
`CRYSTAL_CACHE_DIR=/private/tmp/crig-gate-cache` (see
[Gate baseline](#gate-baseline)). If `crystal spec <one file>` aborts with
`BUG: ... has no type`, that is the toolchain bug in the porting notes, not a red
test: run the whole suite instead — `spec/crig/streaming/relayed_spec.cr` alone
still trips it.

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
[Environment](#environment) first if the drive has dropped — it has dropped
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
[plans/next-target.md](./next-target.md) are **still not in the pin** (re-checked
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

### Re-pinning upstream (the procedure and what has bitten us)

The ordered procedure lives in `AGENTS.md` → **Re-pinning upstream (a new release
tag)**. Read it before touching `vendor/`. This section keeps the lessons that
cost a session, so they are not rediscovered:

- **Sweep semantically after the bump, before planning anything.** The release's
  symbols are often already implemented in the port under another name: v0.44.0's
  `VectorSearchRequest` work turned out to be a *surface* change to
  `src/crig/vector_store/request.cr`, not a new type, because
  `chiasmus_search` found the existing one. A name grep alone would have produced
  a second request type. The sweep is step 4 of the AGENTS procedure for that
  reason.
- **The drift report is not a re-base input.** `vendor_drift.py` extracts with
  tree-sitter (`class`/`interface`/`function`/`method`), while this ledger is
  keyed on the repo's discovery vocabulary (`struct`/`enum`/`trait`/`func`/
  `method`); joining the two by id matches almost nothing. Use it for what the
  path count cannot say — which declarations moved, which ids still claim
  `ported` for something the release deleted (1,155 in v0.44.0), and which phase
  owns the additions (Phase 4's 424 `pub` declarations).
- **Moves need four keys, not two.** Matching a vanished id to a new one on
  (kind, name) alone hands one symbol's `ported` row to another: `func::parse`
  exists in a dozen modules. Area + file stem + kind + name is what worked, and
  even then some real moves (a provider file reorganized into `modality.rs`) are
  missed — those land as `missing` and are re-pointed by the owning phase, which
  is the safe direction to be wrong in.
- **Pin the parser to the ledger's vocabulary.** Regenerating the manifests with
  `auto` while the curated ledger was built by the regex discovery invites a
  whole-ledger mismatch; `PORT_PARSER=regex` plus the kind-vocabulary gate is the
  checked path. Migrating the repo's copied parity scripts (523 lines) to the
  skill's canonical library (872 lines, `# kinds=` scope header) is a reviewed
  change of its own, not part of a re-base.
- **A pin can delete the corpus your specs read.** v0.44.0 reshaped upstream's
  cassettes (85 → 66 `openai/` directories, #2720) and broke 17 cells with
  `No such file or directory`. The fix is the port's own copy plus local-first
  resolution (`spec/cassettes/`, `Crig::Cassette.path_for`), never deleting the
  cells.
- **Record the ratchet in the same commit.** A re-base legitimately re-opens the
  triage bucket (0 → 1,738 in v0.44.0); the ceiling moves with it, and every
  drain lowers it. A session that raises it to add rows has broken it.

### The ledger is current-state, not history

`plans/inventory/rust_port_inventory.tsv` is keyed to the **pinned baseline** in
its own header — today `# baseline=v0.44.0 (2d1071e0…)`. It is a join between two
trees that both churn, so it must be **re-based when the target release changes
and never appended across versions** — otherwise rows keep describing symbols
that no longer exist. The per-release history lives in
`plans/inventory/v<NN>_delta_triage.tsv` (added/modified/deleted, one file per
release, never edited afterwards); v0.44.0's is
[`v44_delta_triage.tsv`](./inventory/v44_delta_triage.tsv) (369 paths) plus
[`v44_delta_symbols.tsv`](./inventory/v44_delta_symbols.tsv) (6,097
declarations, each with the ledger status it had before the re-base).

`make inventory` (`scripts/check_port_inventory.rb`) is what keeps this honest.
It fails on a duplicate or invalid row, on a row naming an upstream symbol the
pinned tree lacks, on an upstream symbol no row mentions, and — the half that
rots fastest — on a `crystal_refs` entry whose **file does not exist**. Line
anchors (`path:12-18`) are advisory and are not compared: they rot within a
single release, so re-point them only when you touch the row.

The v0.43 re-base, measured against the previous ledger: 3,894 rows → 3,721.
1,622 carried over untouched, 807 were the same symbol in a new upstream file
(the note says `Moved upstream in v0.43: was <old id>`), 1,292 were marked
`missing` with a triage note (1,196 symbols new in v0.43, 96 ambiguous keys), and
2,272 rows went with the v0.42 symbols v0.43 deleted — their record is
`v43_delta_triage.tsv` plus git history. 380 rows lost their Crystal evidence to
the spec-monolith split and are now `in_progress` with the reason written down,
rather than claiming `ported` against a file that no longer exists.

The v0.44.0 re-base, measured the same way: **4,082 rows → 4,066**. 2,319 carried
over untouched, 9 moved (one with a kind change: v0.44 turns free functions into
inherent methods), **1,754 v0.43 ids left the ledger** because the pinned tree
has them nowhere — including the 25 rows that were `intentional_divergence` and
Together's 91 model constants — and **1,738 ids new to v0.44.0** are registered
`missing` with the phase that owns each file. That is 42% of the discovered ids
undecided, which is the honest number for a release that rewrote 221 of its 369
paths; the v0.43 release started from 1,292 such rows and drained them one family
at a time.

Three rules from the v0.43 re-base carried over: a moved symbol says
`Moved upstream in v0.44: was <old id>`; a symbol the tree no longer has leaves
the ledger with its record in the per-release artifact; and a row whose evidence
file moved is re-pointed (the `verify` door and Cohere's family are the two known
ones, both still open).

The path triage's per-declaration twin is
[`v44_delta_symbols.tsv`](./inventory/v44_delta_symbols.tsv) (6,097 rows, from
the parity skill's `vendor_drift.py`; `source_id kind change visibility phase
ledger_status upstream_path`). It answers what the path count cannot, and what it
found decided the re-base's shape: **1,155 rows claimed `ported`/`partial` on a
declaration v0.44.0 removed or moved away** — 1,012 test ids (mostly deleted or
renamed provider test files), 105 `const`s and 38 methods. The largest single
cluster was `src/providers/together/completion.rs`, where upstream dropped 91
hand-written mirror types and model constants in favour of the
OpenAI-compatible wire (#2656); the port's copies have no upstream counterpart
and Phase 11 retires them. Those rows are gone from the ledger now — the artifact
keeps the declaration and the status it had, which is how the decision survives
without a `ported` claim the pinned tree cannot back.

### Environment

**The gates need no credentials.** Every spec that exercises a `from_env`
stubs its variables for the duration of the example (the `*_with_env` helpers),
so `make format`, `make lint` and `make test` pass on a machine with no keys at
all. Never add a spec that reads a real key.

**A damaged `temp/crystal-cache` is worse than a dropped mount.** The volume has
also damaged a directory *entry* rather than the mount: `temp/crystal-cache`
became unreadable, unremovable and unrenameable (`Invalid argument` on `ls`,
`rm`, `rmdir` and `mv`, while a write at the volume root still worked), which
failed all nine probe-backed examples and then `ameba` (`Unable to get file
info: 'temp/crystal-cache'`) even though nothing in the checkout was wrong. The
probe cache now lives under `Dir.tempdir` (`CRIG_PROBE_CACHE_DIR` overrides it,
`chore:` commit 825fef4), so the suite can no longer create one inside the
checkout; the leftover directory was renamed to `temp.broken/`, which is
excluded through `.git/info/exclude` until a `diskutil repairVolume` can clear
it. If `ameba` or `git status` starts warning about a path under `temp/`, this
is what it is.

A **live probe** (an `examples/*.cr`, a manual `from_env` call, or typing the
next slice's request against the real API) does need the provider's variable
exported. The ones the recently landed families read:

| Provider | Variable | Read by |
| --- | --- | --- |
| typesafeai (Jev) | `JEV_TOKEN` | `Typesafeai::JevConfig.from_env` (a blank value is refused: `"JEV_TOKEN credential is empty"`) |
| Cohere | `COHERE_API_KEY` | `CohereConfig.from_env` |
| VoyageAI | `VOYAGE_API_KEY` | `VoyageAiConfig.from_env` |
| Anthropic | `ANTHROPIC_API_KEY` (+ `ANTHROPIC_BASE_URL`) | `AnthropicConfig.from_env` |
| Gemini | `GEMINI_API_KEY` | `GeminiConfig.from_env` |
| Azure | `AZURE_API_KEY` / `AZURE_TOKEN`, `AZURE_ENDPOINT`, `AZURE_API_VERSION` | `Azure::Client.from_env` |

Every other family names its variable in its dialect or config (`api_key_env`),
so read it there rather than trusting a list that drifts.

**Where to put a key** so a fresh login shell has it: `~/.zshenv` (zsh sources it
for every shell). The Jev endpoint and model are configuration, not env —
override them with `JevConfig#with_endpoint` / `#model`.

### Crystal porting gotchas (learned the hard way; do not rediscover)

- **An instance variable's type is resolved before a later file's alias.** Writing
  `@liveness : LivenessFn?` in `src/crig/tool.cr` fails with "inferred to be Nil,
  but Nil alone provides no information" when `LivenessFn` is declared in a file
  that must load *after* it (every file opening the generic `Crig::Tool` namespace
  does). Spell the alias' expansion out in the ivar and name the alias in the doc
  comment. Method signatures are fine — only ivars are resolved eagerly.

- **An instance variable cannot be typed `Object` or `Reference`** (`can't use
  Object as the type of instance variable`), even though a local
  `Array(Object)` is legal and a *method* may return `Object`. Upstream's
  `Arc<dyn Any>` therefore becomes an abstract `ScopeBox` whose `ScopeOf(V)`
  holds the value at its own type, with `value : Object` as the return a reader
  narrows (`is_a?` then `as`) — see `src/crig/tool/scopes.cr`. The boxes share
  the attached objects, which is what the `Arc` clones did.

- **A single-file `crystal spec <file>` can crash the compiler, and that is not
  your change.** Crystal 1.22.3 hits `BUG: ... has no type` in codegen for some
  programs that the whole suite compiles, so `crystal spec spec/.../x_spec.cr`
  may abort while `make test` is green. Three shapes were caught doing it:
  virtual dispatch over an erased box (`ErasedModel`/`ErasedStream`, which is why
  both are proc boxes now — a box has no dispatch), a generic iterator
  instantiated per stream (`RelayIterator` became the concrete
  `RelayedIterator`), and a condition that tests a nilable struct directly
  (`x || raise`, `raise ... unless x`, `break if x.is_a?(Stop)` inside a
  `loop`). Diagnose a red spec by running the suite, and if a *new* instantiation
  is what crashes it, prefer a proc box or a named `.nil?` test over a `loop`
  that pulls a virtual iterator.
- **The erased layer is a box of calls, not a class hierarchy.** `ErasedModel`
  and `ErasedStream` hold procs (see above). Relaying is a *completion's*: the
  bus carries completion events and a completion response, so `DynModel#relay`
  is only ever typed for a completion handle, and `Streamed#into_relay` casts
  its fold for the same reason.


- **A divergence must be earned; a blocker is a plan item.** Diverging is only
  allowed when Crystal cannot express the behavior or does it better without
  changing what a caller observes (see `AGENTS.md` principle 2 and
  `docs/coding-guidelines.md`). Keeping a type upstream deleted — the v0.42
  `MistralTranscriptionResponse` was the last instance — is extra surface, not
  a port: retire it, or register it in the target phase's **Deferred into this
  phase** list with its upstream reference, its stand-in file and the spec that
  must stay green. Note it in the inventory as `intentional_divergence` only
  when it survives that test.
- **`include Trait(M)` needs `M` defined earlier in load order.** (The
  transcription family is retired; this still applies to the image- and
  audio-generation traits until their own retirement.) Reopening a
  client in a new file to `include Crig::TranscriptionClient(Crig::Providers::X::TranscriptionModel)`
  fails with `undefined constant ...::TranscriptionModel` when the model's file
  is required later in the same file (Groq's monolith hit this): require the
  model file *before* the include, or move the include into the file that
  requires it.
- **Media wires carry no dialect envelope hook.** Upstream's `encoded()` helper
  applies `quirks.hooks.modality_envelope` (only Copilot sets one), so its
  transcription/image/speech requests get the editor identity. The port keeps
  that envelope in the Copilot *client* (no dialect hooks — see `Dialects::COPILOT`)
  and its media wires follow the same rule; the Copilot client exposes no media
  models. `Embeddings`/`Models` and now `Transcriptions`/`Speech` take
  `with_headers` for a client's envelope (OpenRouter's app identity is the
  first media caller), so give a media wire `with_headers` rather than adding
  hooks. The image wire still has none — add it with its first such caller.

- **No associated types.** `Op::X` resolves only inside method bodies — never
  in instance-variable types, `abstract def` signatures, or
  superclass/parameter type positions. Thread parts as explicit type params:
  `Shared(Op, E, EndT, F)`, `Decoder(Op, DE, Frame, OutT)`,
  `Json(Op, EndT, OutT)`. `W::X` also fails in method signatures (it works in
  bodies), so pass a wire's parts explicitly.
- **`next` is a keyword.** The stream method is `next_item`
  (`src/crig/streaming/streamed.cr`).
- **`Exception` owns `@message`.** Use a different field name
  (`WireSlotCount#message_index`).
- **`Iterator#next` returns `T | Iterator::Stop`**, not nil.
- **`self` return type on a generic class method fails**; annotate the concrete
  type (e.g. `Opening(Frame)`).
- **Folds are structural, not traits.** A fold includes `Wire::Fold` and defines
  `absorb(event)` / `finish(end, reply)`; `Whole(Op)` requires
  `End == Response` in Crystal.
- **OpenAI Chat drops a reasoning-only assistant message** (it needs text or a
  tool call), so Chat encode specs must include text.
- **ameba** rejects `not_nil!` in `src` (use `.as(T)`), `return nil` in control
  expressions (bare `return`), and `else nil` in `case`; it also enforces
  cyclomatic complexity. Put `# ameba:disable Metrics/CyclomaticComplexity`
  immediately before the `def` (after any doc comments, not before them).
- **The full `crystal spec` run can abort mid-way under machine load**; re-run
  before treating it as a failure.
- **`finalize` is `Object#finalize`.** The GC finalizer hook owns that name, so
  a body-rewrite method must be `finalize_body` (a `finalize` taking a body
  fails to compile as a 0-arg destructor).
- **Enum predicates split camel-case.** `BodyRewrite::DeepSeek` is
  `deep_seek?`, `OpenRouter` is `open_router?`; a `case` over the enum must
  list every member or the compiler rejects it.
- **Crystal serializes a one-part system message as a bare block**
  (`{"type":"text","text":…}`), while upstream's `Message::System` always
  sends an array of blocks. Rewrites that touch system content (OpenRouter's
  prompt cache) rebuild the array form; do the same rather than mutating the
  bare block.
- **`shard.lock` is a pre-existing unrelated modification.** Never stage or
  commit it; stage explicit paths.
- **`x[k] = v if w = y` does not narrow `w`.** Crystal types the right-hand
  side from the declared method, not from the assignment in the condition, so a
  `String?` reaching a `String` parameter is an error. Bind it in a nested `if`.
- **A helper method cannot stand in for a namespace.** `private def ns = SomeType`
  returns the type as a *value*, so `ns::CONSTANT` is a compile error; use a
  top-level `private alias Ns = SomeType` in the spec instead.
- **Struct equality is structural**, which is what the dialect's "is this the
  registered definition" check relies on (`Dialects.by_name(name) == self`): a
  dialect built by `with_base_url` differs and refuses to persist by name.
- **A spec's private top-level helper reports a mismatched argument as
  "undefined method".** A `private def` at the top level is a private `Object`
  method callable from the spec's own classes, but a wrong literal type
  (passing `3` where the helper takes `Int64`) surfaces as `undefined method
  'helper' for Foo` on the enclosing class, not as an overload error: read the
  argument types before hunting for a scoping problem.
- **`OneOrMany.many` raises on an empty list** (and `StreamedTurn#choice` is
  one). A streamed reply's fold always carries at least its initial empty text
  item, so the driver never feeds `assembler.finish` an empty choice — which is
  what lets `StreamedResolution::Ignored` release a turn the model emptied.
- **Cleanup after a raising close.** Upstream `close_pending` returns
  `Result`, so it removes the buffered entry before returning the error.
  Crystal raises, so the removal lives in the `ensure` of a helper
  (`Turn#close_pending_slot`); anything after the raising call never runs.
- **`if x = @y` treats `false` as absent.** Crystal's `if value = @field` is a
  nil-check, but a `Bool?` field holding `false` also fails it — so an option a
  caller set to `false` silently disappears (hit twice: VoyageAI's
  `truncation: false`). When `false` is a value, bind it and test `.nil?`.
- **`JSON::SerializableError` *is* a `JSON::ParseException`.** A typed decode
  failure survives `.as(JSON::ParseException)` and any `rescue` written for
  parse errors, so a corrupt-frame slot that must hold a parse failure needs
  one built from the message, not the original object.
- **`Crig::Tool` is a generic module** (`Tool(Args, Output)` in
  `src/crig/tool.cr`). A file that opens `module Crig::Tool` must be loaded
  after that declaration, so a generic-agnostic file (the error report) may only
  *reference* `Tool::ToolErrorKind`, never require the tool's files.
- **An overloaded `self.new` can recurse.** A `self.new(api_key : String |
  Secret)` next to the auto-generated `new(Secret, String)` resolves to itself
  and overflows the stack; put the union in the single `initialize` instead.
- **Reaching an ivar through an accessor inside `initialize` breaks the
  "explicitly initialize" check.** Calling `self.api_key` (or any method reading
  `@secret`) *before* the later ivars are assigned fails with a message naming
  the **later** ivar ("this 'initialize' doesn't explicitly initialize
  `@base_url`"), even though its assignment is right there. Resolve the token
  into locals first, then assign the ivars in order.
- **`HTTP::Headers` has no `#keys`.** Iterate it (`each { |name, _| }`) to assert
  a header set.
- **A wire must `expose` a `Wire::Secret`, never interpolate it.** `"Bearer
  #{@provider.api_key}"` renders the sentinel and sends `Bearer [redacted]`; the
  reloaded-config sentinel cell caught exactly that in Cohere's chat wire, which
  is why every wire has one.
- **A spec transport that must produce a response's `raw` needs
  `Opened#with_document(...)`.** Frames alone leave `raw` nil, because
  `Driver::Model` takes `shared.document` from the transport, not from the
  frames.
- **The legacy provider reply types often require fields the recorded replies
  omit** — `Cohere::Meta#warnings`, `VoyageAI::Usage#prompt_tokens` — so a wire
  that reuses them fails on the recorded fixture. Read the wire's own reply
  shape (upstream's `CohereEmbeddingResponse`, `VoyageEmbeddingResponse`) instead
  of coupling to the legacy type.
- **Through `Driver::Model` an `EncodeError` arrives as `ProviderError`**
  (`"RequestError: …"`). To pin the encode failure itself, call `wire.encode`
  directly and assert `error.provider_error.kind.request?`; to prove nothing was
  sent, drive the wire through a recording transport and assert it recorded
  nothing.
- **A `case` over an enum with `when .a?, .b?` and no `else` types the result as
  nilable.** Add an `else` (or `in` with every member) before using the value.
- **ameba wants `getter?` for a `Bool` getter** (`has_more`), and flags a
  `Metrics/CyclomaticComplexity` disable unless *that* method trips it — prefer
  splitting an event dispatcher into one small handler per event over disabling.
- **`2_u64?` is not a literal.** Writing a nilable scalar as `2_u64?` inside a
  literal makes the parser read `?` as a ternary and fail with "unterminated
  tuple literal" or "expecting token '->'". Write the plain literal and let the
  declared type (`Array(Tuple(String, UInt64?))`) do the widening.
- **`JSON::ParseException.new` takes `(message, line, column)`.** There is no
  `(message, location)` overload; `pull.location` is a `{line, column}` tuple, so
  pass `pull.location[0], pull.location[1]`.
- **`x || raise E.new(a, b, c)` parses as `raise(E.new(a), b, c)`.** With a
  three-argument exception constructor the `raise` swallows the rest of the
  argument list and fails with "wrong number of arguments for 'raise'". Bind the
  value to a local and compare it, then raise, or give the constructor one
  argument in that position.
- **An implicit-path `case` narrows an enum, not a struct that holds one.**
  `case @provider in .registered?` fails with "undefined method" because the
  receiver is the struct; write `case provider.kind in .registered?` and read the
  struct's fields inside the branch.
- **ameba wants `unknown?`, never `is_unknown?`.** `Naming/PredicateName` flags
  an `is_`-prefixed predicate; the port's own idioms (`empty?`, `unknown?`) are
  the versions to use even where upstream spells `is_empty`/`is_unknown`.

### Chunk status by phase (v0.43.0 history; the live table is [plans/parity/v44-active.md](./parity/v44-active.md))

| Phase | Focus | Status |
| --- | --- | --- |
| 0 | Delta triage and regression corpus | complete |
| 1 | Collection and usage semantics | in progress — usage/cache-cost, empty-turn validation, stream vocabulary, and the `ProviderResponseError` verdict are done; the `message.rs`/`provider_response.rs`/`streaming/mod.rs` data-shape and the `Streamed`/`Relayed` wiring are pending |
| 2 | Wire model and transport ownership | complete — framing, the frame classifier, `Secret`, `Encoded`/`Body`, the model-listing corpus, the `wire.rs` data-model vocabulary, the synchronous reply-decode core, the `Wire` contract plus the frame-fed `Driver`, the transport reply vocabulary (`Exchange`/`Opened`/`Opening`/`Transport`), `Driver::Model` (`call` + `stream` with `Streaming::Streamed`), request validation (`Operation#validate`/`Wire::RequestError`), the completion operation (`Completion`/`Finish`/`Turn` + `Streamed#partial`/`message_id`/`reasoning_issuer`), the buffered pending-call writer (`CallFragment`/`Pending`/`call_fragment`/`announce_pending`/`decorate_pending(_at)`/`pending_*`/`close_pending`/`drop_pending`/`DuplicateCallId`), the relayed completion stream (`Relayed`/`Streamed#into_relay`/`RelayedStream.relay`), the non-completion operations (`Embedding`/`Embedded`/`Stamp`, `ModelListing`/`ModelPage`/`Driver.follow_cursors`/`Driver::Model#list`), and the OpenAI Chat stream decoder (`Thoughts` + `OpenAI::Wire::Chat`), the HTTP transport (`Driver::HttpTransport` over any `HttpClientExt`), and the bundled client (`HttpClient::Native` over Crystal's `HTTP::Client`, with `ChatWire` + `Driver::Model` proven end to end over a real socket) are done; the `Encoded` observation projector hooks and the observing transport are Phase 6, `Verify` and `Rerank` landed (with the dialect table's embedding width policy and the rerank limits), the unary failure is enriched with the reply's status/request id/headers (upstream `driver.rs`'s `enrich`), and the `Encoded` observation hooks plus the `Traced` fold are Phase 6's (see its row) |
| 3 | Client collapse to `Provider` + `Has*` | not started |
| 4 | Operations and unified errors | complete except its modality/span item, which moves with Phase 6 — the unified `ProviderError`/`ErrorKind`/`ErrorReport` (with `ErrorKind::Tool` carrying its own kind beside it), the transport's failures, `Model#verify`'s verdict, a failed page's provider/path, the relay's report, `EncodeError` on every encode path, the wire/writer stand-ins, the embedding boundaries, the tool/memory report conversions, the whole `error/tests.rs` taxonomy ledger (with the observe boundary registered at Phase 6), and credential/diagnostic redaction on every surface that has a wire (the `CompletionError` and `Client::VerifyError` stand-ins are deleted; the legacy clients' credential-value sweep is Phase 9's, `BearerAuth` done) |
| 5 | Transcripts, ids, reasoning provenance | in progress — counter/newtype ids, the transcript validator, the reasoning-provenance primitives (`Issuer`, `SealedReasoning`, `Reasoning#sealed`, the OpenAI-family issuer helpers), the sealed-reasoning message wiring plus `replayable_to`/`replays_to`, and the Anthropic, Gemini, Ollama, Cohere, OpenAI Chat, OpenRouter, and relay-front encoders (decode attribution and request-side replay) are done; the model label (`ModelRef`) is done and the signature-slot round-trip specs are pending |
| 6 | Observe scrub and telemetry spans | complete — the scrub helpers, `SseTail`, `ProviderError#boundary`/`AdapterErrorBoundary`, the `Traced` fold and canonical completion/embedding/rerank spans (with parent adoption and its near-miss warning), the opt-in content flag, system instructions and semantic-convention DTOs (document placement and agent recording included), `Encoded`'s projector hooks with the observing transport, the Chat/Anthropic/Responses wire projectors, truncated-stream retryability and the adoption/near-miss/tool-use cells; the non-completion modality spans moved to Phase 11 with their operations, and attempt endings are Phase 12's effect-bus item |
| 7 | OpenAI-family wire parity | complete — the provider-model half, the run surface, the Responses decoding and the Responses wire's descriptor/encoder are complete (every OpenAI-compatible provider model rides `ChatWire`; the buffered and streamed drivers agree on what the hooks see; the Responses decoders fold alike, repair codex envelopes, capture the terminal record as `raw`, skip unmodeled parts and invented frames, fail on corrupt or provider-failed frames, and keep a reasoning item's visible text and signature; the ChatGPT dialect applies its request rules through the Responses wire and folds the codex stream through its decoder; the Responses wire is complete in all three slices — descriptor, encoder, decoder and now the `OpenAiWire` dialect configuration, which states every dialect's identity and policy as data and rebuilds either wire from a storable `OpenAIConfig`). Its last piece — Copilot's non-chat routes — landed too: embeddings through the shared wire with the editor envelope, and a catalogue wire of its own for `vendor`/`capabilities.type`. Phase 7 is complete |
| 8 | Gemini caching and usage mapping | complete — cached-content request types/client/status triage, the listing ceiling, the usage mappings, the `cachedContents` wire and all four automatic-caching slices (request math, stateful `CacheBook`, book I/O, the wrapping `Caching` transport) landed first; **its two deferred items closed on 2026-11-20**: `Model#caching(&book)` (`src/crig/providers/gemini/caching/model_caching.cr`, the same wire over the caching transport with the wire's `thought_replay`) and the retirement of the port's own `CachedContentClient` (deleted, its 14 lifecycle cells re-pointed at the `cachedContents` wire's verbs). Do not re-open |
| 9 | Anthropic, Cohere, remaining providers | complete — model families, mid-conversation placement, rejection-of-forced-tool-choice, the deferred wires (Anthropic's and Gemini's credential checks, VoyageAI's rerank wire, which retired `RerankError`), Gemini's `gcp.gemini` provider name, the credential-value sweep (the per-client `api_key : String`, one family per commit), Cohere's configuration/redaction leg, the per-provider deltas, **typesafeai** (its wire/configuration, typed answers and validation, and the question DSL with its raw-text id validation), `with_static_prefix_cache_ttl`, and the wire-storage run through every family — the OpenAI family's **Responses** and, last, **Chat** wires now hold `OpenAIConfig` and store upstream's field set — are done. Gemini's GenerateContent, embedding and Interactions wires have **landed** (2026-11-20/21), and so has the last one: the **OpenAI route-dispatching wire** with the dialect hooks (2026-11-21, all 25 rows — `wire/route/open_ai_wire.cr`, `open_ai_event.cr`, `open_ai_decoder.cr`, `wire/dialect_hooks.cr`). The phase is complete; the only leftover is the docs-only provider-removal ledger |
| 10 | Vector stores, embeddings, loaders | complete — distance determinism, in-memory-store fixes, image helpers, the EPUB strip-XML port, `ErrorReport.from(VectorStoreError)`, the WASM bounds/`InsertDocuments` trait, the builder/request/LSH diffs (including `additional_params`), the finite-ranking characterizations and the PDF loader's literal-string extraction all landed |
| 11 | Media modalities | complete — the audio/image/transcription builder fixes are done, and so are the three operations with their stamped responses and canonical spans (moved from Phase 6), plus the transcription, image-generation and speech wires; every `openai_vendor!` provider now uses the wires it exposes — OpenAI and Azure (all three), OpenRouter (transcription and speech), Groq and Mistral (transcription), plus xAI, Hyperbolic, Venice, Hugging Face (its model-addressed routes) and Gemini (its own `generateContent` wires); the three upstream provider-response test files are ported and every media model trait is retired |
| 12 | Non-core crate splits and ECS scope | in progress — the `rig-cassette` decision is recorded and revised: its replay half is ported as `Crig::Cassette` in `spec/support/` and complete (the engine, the recorded unary/stream `fold_both`, terminal-record and request-encoding cells, and the `truncated_turn_matrix`). **The effect bus's vocabulary is landing**: the key grammar, the row algebra (`EffectRow`/`RowGap`/`RowDiff`, `EffectFamily`, the two descriptors), the delivery vocabulary (`EffectId`/`Delivery`/`DeliveryKind`), two answer payloads, the embedding answer, the rerank, tool-output and tool-result wire forms, **`Outcome` — the answer half, with its decision on record** (the erased completion response is `CompletionResponse(JSON::Any)`), **the request payloads** (`EmbedInputs`, `RerankRequest`, `MemoryOp`, `RetrieveQuery`, with the vector-search wire forms they sit on) and **`CompletionRequest`'s wire form**, with the `Document`/`ToolChoice` shapes it needed, **`EffectKind`** (both halves of the vocabulary), **`EffectRecord`** with `ToolResultContext`, and **the two descriptors' tagged serde** — the bus's DTOs are complete — **the observation log** and its adapter half (the sink, the trace, the facts, the comparison, the provider-boundary fact and the live context), **`Driver::DynModel`** with the driver's observation seam, **the registry's model door**, **`Serve::Dispatch`** (the serve layer's first value), **`Serve::Reply`** with its `StreamTap` and the `Folded` slot a layer's tap writes (its second), **the handler runtime** — `Serve`/`Handler`/`HandlerErased`/`ErasedHandler`, the `Observe`/`Observed`/`ObservedStream` observer machinery, `Reply#into_stream`/`#observed` and `Operation::Completion.events_of` — **the three model adapters** (`CompletionModelAdapter`, `EmbeddingModelAdapter`, `RerankModelAdapter`, with `Serve.wrong_family`) **the registry's handler door** (`ProviderConfig#completion_handler`, which also closed a real gap: `Dialect#default_endpoint`, so a stored Copilot preset reaches its account's host) and **the layer vocabulary** (`Decision`, `Verdict`, `Intercept`, `Layer` with its streamed verdicts, and `ErasedHandler#layered`) and **the dispatch scopes** (`Tool::Scopes` over `ScopeOf` boxes, `Dispatch#with_scope`/`#scope`/`#scopes`, `ToolContext`'s scope half and `PublishedContext`), **the tool adapters** (`ToolAdapter` with `retrievable`, `ToolFn` with `ToolCallback`, and the `dispatch_context`/`publish` helpers) and **`MemoryAdapter`/`RetrieveAdapter`** (labelled backends, and the `VectorStoreIndex` trait's id-only search) **the liveness probe with the managed-registry contract** (`LivenessFn`, `DynamicTool#is_live`, `ManagedToolToken`, `ManagedToolSink`) **the observation publication** (an observed send publishes its facts to the log as they happen; only an unobserved send is kept as a value) and **the deferred answer** (`Answer`/`Resolver`/`SinkClosed`, the rendezvous whose awaiting half is the `HandlerFuture` divergence), all red first. The serve runtime is complete, **the packaging decisions are recorded (2026-11-20)**: the dated section in `plans/v43.md` says what ships (the `rig-cassette` replay harness, the completion writer, the recorder as an interface, the effect family behavior) and what does not (the effect log's production half, `rig-ecs`/bedrock, the local wire — 6 rows, plus `observe::trace` and the three family markers, all now `intentional_divergence`). **The completion writer has landed** (`StreamWriter` + `Reply.written` over a fiber and an unbuffered channel, `Reply#close` for a consumer that stops pulling, `serve_inline`/`serve_inline_with`, and six cells in `spec/crig/serve/writer_spec.cr` plus five in `spec/crig/serve/serve_inline_spec.cr`). Next: the two cells a pending drop states without futures, then the recorder, then the effect family behavior — the last code this phase owns |
| 13 | Corpus, inventory, release gate | **complete (2026-11-21)** — the ledger is re-based on the pinned tree and gated (`make inventory` in the Definition of Done), its mis-pointed evidence is caught by `ledger_refs_spec.cr`, its v0.42 deferred-test boilerplate is drained to zero behind a ratchet, the re-base's own triage markers are **1,293 → 0**, and the `in_progress` bucket the re-base demoted is **375 → 0**, both behind ratchets in `spec/crig/ledger_triage_spec.cr`. The corpus is adopted: `pull_protocol`'s seven cells in `spec/crig/serve/pull_protocol_spec.cr` (which found and fixed the layer's missing stream truncation) and `websocket_off_runtime`'s cancelled-read cell as a recorded divergence. Every row is now `ported` (3,519) or a documented `intentional_divergence` (202) — **none `missing`** — and the four gates plus the adversarial parity script are green |

### Last landed (recent; the full history is `git log --oneline`)

- **Phase 6 slice 5 — OpenAI Chat replay adoption (2026-11-28)**:
  own-dialect target on direct/routed descriptors, shared preparation and native
  replay encoder, identity-keyed ids, media policy and pinned hash vectors.
  Twelve new characterization examples; one row drained (missing 724; ceiling
  668). All four gates pass (644 lint files, 4,849 examples). Next: Azure Chat target, other provider adopters,
  native decoder/writer integration, citations and adoption guards.

- **Phase 6 slice 4 — completion preparation and fold-owned provenance (2026-11-28)**:
  routed replay descriptors and returned prepared requests on both driver paths;
  requested/reported identity, context, stop/error/unknown-finish policy in
  responses and agent history; copy/JSON preservation. Twenty-one new examples,
  12 rows drained (missing 725; ceiling 669). Four gates pass: 642 lint
  files, 4,837 examples, 4,066 inventory rows.
  Next: provider replay/legacy readers, citations and adoption guards.

- **Phase 6 slice 3 — shared target-aware history (2026-11-27)**: adapter,
  target/replay policy, identity-keyed aliases, error results and the public
  target-aware request door. All 17 original history tests plus eleven boundary
  cases; 28 new examples, 45 rows drained (missing 737; ceiling 679).
  Four gates green (639 lint files, 4,816 examples, 4,066 inventory rows).
  Next: actual preparation/fold-owned provenance; legacy issuer/positional ids,
  provider metadata readers, citations and adoption guards remain registered.

- **Phase 6 slice 2 — native block/message lifecycle (2026-11-27)**: native
  slots, v1 projections/current/stale lookup, canonical/opaque laws, flattened
  assistant origin/stop and turn helpers; StopReason/turn_failure and normalized
  malformed ToolFunction arguments. Five original native and five message tests
  signed off; 17 new examples, 32 rows drained (missing 782; ceiling 724).
  Four gates green (621 lint files, 4,788 examples, 4,066 inventory rows).
  Next: target-aware history adaptation; legacy storage/readers and opaque
  writer adoption registered explicitly in Phases 6/7.

- **Phase 6 slice 1 — native provenance values (2026-11-27)**: five value
  types, eleven red-first specs and pinned Rust fingerprint vectors. Thirteen
  declaration rows ported; missing 814, ceiling 756. Four gates green (4,771
  examples). Next: integrate block/message native lifecycle and port the five
  original native tests before history adaptation.

- **Phase 5 slice 18 — ledger reconciliation (2026-11-26)**: all 58 reviewed
  rows audited, 1 existing characterization proven, 1 Copilot sparse-usage fix,
  56 still missing and explicitly
  registered in Phases 6–7. Phase 5 complete. Next: Phase 6 native provenance
  foundations from `completion/message/native.rs` and its tests. Four gates
  green (4,760 examples).

- **Phase 5 slice 17 — Ollama split raw placement (2026-11-25)**:
  actual wire on FinalBody, five native-body/reuse specs plus the original
  precedence cell, two shared-merge ownership fixes. Four rows drained.
  Four gates green (4,758 examples). Next: reconcile the 57 ledger rows still
  assigned to Phase 5 before closure.

- **Phase 5 slice 16 — the out-of-tree decoder (2026-11-25)**: both original
  vendor-decoder cells (late ids and exact unary/streamed documents). The two
  adoption guards remain missing and are registered in Phase 6 with their
  absent provenance prerequisites. Four gates green (4,753 examples).
  Next: Ollama's `raw_beats_typed` split mapping.

- **Phase 5 slice 15 — the triage/WARN guards (2026-11-25)**: nine specs
  guard the single policy driver, distinct classifier/serde scopes and complete
  WARN bodies; unexpanded macros cannot hide a site. Five rows drained.
  Next: the runtime/replay adoption cells, then the out-of-tree document cell.
  Four gates green (4,751 examples).

- **Phase 5 slice 14 — the serde wall (2026-11-25)**: seven source-guard
  specs and 128 justified raw/typed JSON patterns; malformed and stale entries
  fail. Inventory: 3,057 ported / 170 divergences / 839 missing. Next: the
  triage/WARN guards and their scope/capture self-tests, then the adoption and
  out-of-tree cells. Four gates green (4,742 examples).

- **Phase 3's slice order written down** (`a875899`, `docs:`): the catalog needs
  `ProviderId`'s catalog variant before anything compiles against it, so that lands
  alone first; then the catalog with `models.json` copied verbatim, then
  `ModelSpec::validate` with the guarantee-4 walk, then connect-by-reference.
- **§12.1's Anthropic caching deletion** (2026-11-23, `port:`, `8459652`):
  `with_automatic_caching`/`with_automatic_caching_1h`/`automatic_caching?`/
  `automatic_caching_ttl` deleted from the model and the `Messages` wire, with
  their params, stored fields and the typed-versus-raw TTL conflict;
  `with_prompt_caching`, `with_static_prefix_cache_ttl` and `CacheTtl` stay, and a
  raw top-level marker is now the only top-level marker. A retirement spec pins it;
  five Anthropic caching cells moved `ported` → `missing` because upstream drives
  them through `cache(Short/Long)` now (ceiling 1,682 → 1,687, with the record).
- **The `option_matrix` golden** (`85986ba`): nine completion wires × eight
  options, each set alone, against `Merge`/`Push`/`Omit`/`Refuse` cells — all
  `Refuse` until a provider phase maps the option, with a fake row proving the
  comparing cells.
- **The pre-encode option check** (`7e4f6d9`): `Wire::Operation#prepare` +
  `Operation::Completion#prepare` running `Merge.check` in the driver beside
  `validate`, in both modes, so a refused option reaches no encoder.
- **The one completion-body merge** (`af07ca8`): `Options::{FinalBody, BaseInput,
  RawAt}` + `Merge` — `FinalBody.request_params` the only builder (private
  `initialize`), precedence base → mapped options → `additional_params`, each
  refusal under the request's policy, `Merge.param` the sanctioned pre-encode
  reader.
- **The request carries its options** (`d34110a`): `CompletionRequest#options` +
  `#options(value)`, written only when not default, so a request that sets none is
  byte-for-byte the v0.43 document.
- **The `map_options` door** (`59d0db6`): `Options::Mapper`, a completion-only
  marker whose `abstract def` fails an includer that does not answer, included by
  all nine completion wires, with a compile-time walk.
- **The option mapping vocabulary** (`5891676`): `Options::{OptionFields,
  Mapping, OptionMap}` + `GenerationOptions#fields`, guarded by `OptionMap`'s
  eight-argument constructor.
- **The typed generation options** (`13ff916`): `Crig::Completion::Options::*`
  with `ProviderError.unsupported_option`/`EncodeError.unsupported` as the carrier.
- **The streamed vocabulary reads back on its own** (`6fa2b0a`): `StreamEvent`,
  `Part` and `Item(StreamEvent)` decode, and `Transcript.parse_prefix` reads
  through the type instead of the deleted private mirror.
- **The non-exhaustive guard** (`1ce3de4`): each marked enum's doc comment names
  its exhaustive cases and `non_exhaustive_guard_spec.cr` walks every member;
  Crystal forbids an `else` on an exhaustive case, so the compiler is the guard.
- **The typed tool name** (`d23d17e`): `Crig::Completion::ToolName`, refusing an
  empty name at construction and on decode, carried by `ToolDefinition#name`.
- **Phase 1's third slice — media constructors name their encoding**
  (2026-11-23, `port:`): upstream's #2685 landed: `UserContent.audio` becomes
  `audio_base64`, `document` becomes `document_text`, and `document_base64` joins
  them, so a constructor states its encoding (video's trio already did). Every
  call site follows (the OpenAI chat decoder's `input_audio`/`file_data` arms and
  five providers' specs), and `spec/crig/completion/media_constructors_spec.cr`
  pins each source kind plus the absence of the old names. The chat decoder's
  `file_data` arm keeps the `string` source it had — splitting the data URL into
  `document_base64` is registered for Phase 8, because #2685 renamed
  constructors without changing a decode path.
- **Phase 1's second slice — the vector-search surface** (2026-11-23, `port:`):
  upstream's #2683 landed: `additional_params` is gone from
  `VectorSearchRequest`, its builder and its wire form (a v0.43 payload reads
  back without it), and a backend's sample ceiling is a typed
  `VectorStoreError::SamplesOutOfRange` reporting `ErrorKind::Request`,
  non-retryable, instead of a builder string. Two new cells in
  `spec/crig/vector_store/request_surface_spec.cr`; the request's wire and
  builder cells were re-pointed at the new shape and the cell that exercised the
  removed field retired with the API. Ledger: the upstream
  `samples_out_of_range_is_a_non_retryable_request_error` cell is drained, so the
  triage ceiling is **1,730 → 1,687**.
- **Phase 1's first slice — the cost of a turn** (2026-11-23, `port:`):
  `Crig::Completion::Cost` (`src/crig/completion/cost.cr`) is v0.44.0's USD cost
  type — optional input/output/cache_read/cache_write parts, a required `total`,
  parts omitted on the wire, `from_parts`/`from_total`, part setters that leave
  the total alone, and `+` that always sums the total but keeps a part only when
  both sides know it. `Usage` moved out of the `completion.cr` monolith into
  `src/crig/completion/usage.cr` and gained `cost`; its sum now follows v0.44's
  rule (an unreported side is the identity, and a summed cost is unknown when one
  side reports none). `spec/crig/completion/cost_spec.cr` carries the seven
  upstream cells plus the sum rules. Ledger: 8 rows drained and `is_reported`
  re-pointed at `usage.cr`, so the triage ceiling is **1,738 → 1,730**.
- **The v0.44.0 ledger re-base** (2026-11-23, `port:`): the curated ledger moved
  from the v0.43.0 tree to `2d1071e0`. Measured: 4,082 rows → 4,066 — 2,319
  carried untouched, 9 moved (each recording `Moved upstream in v0.44: was <old
  id>`; one carried a kind change, because v0.44 turns free functions into
  inherent methods), **1,754 v0.43 ids are gone from the pinned tree** (their
  record, with the status each had, is `v44_delta_symbols.tsv`), and **1,738 ids
  new to v0.44.0 are registered `missing` with the phase that owns each file**.
  Statuses: 2,151 `ported`, 177 `intentional_divergence`, 1,738 `missing`. The
  marker ceiling in `spec/crig/ledger_triage_spec.cr` moved 0 → 1,738 in the same
  commit, so the drain is a visible ratchet that can only fall. The generated
  manifests were regenerated with the `regex` parser (the vocabulary the ledger is
  keyed on): 2,688 API items and 1,378 tests. `make inventory` reports "4,066
  items tracked" and the three ledger specs are green.
- **The v0.44.0 pin and its plan** (2026-11-23, `chore:`): `vendor/rig` moved from
  v0.43.0 to `v0.44.0` (`2d1071e0`), and the new target opened as
  [`plans/v44.md`](./v44.md) — 17 phases whose first six follow upstream's own
  `TYPED_OPTIONS` `P1…P6` stack (typed generation options, model catalog with
  connect-by-reference, typed provider options and reply extras, one `raw` shape,
  citations and cost) and whose remaining phases rewire the providers and the
  shared layers onto them. The delta is recorded as
  [`plans/inventory/v44_delta_triage.tsv`](./inventory/v44_delta_triage.tsv)
  (369 `rig-core` paths: 119 added, 221 modified, 27 deleted, 2 renamed, over 69
  commits) with its method and deletion table in
  [`plans/v44_phase_0_triage.md`](./v44_phase_0_triage.md). The pin changed only
  `vendor/rig` and `plans/`, and left the ledger keyed to a tree that no longer
  exists under it (`make inventory` failed with 1,747 unledgered ids, the same
  state the v0.43 pin commit left); the re-base landed the same day — see the
  entry above.
- Phase 13 — **the async test reconciliation; the last v0.43.0 item closes**:
  `scripts/parity_inventory_lib.rb` now discovers every test attribute form
  (`#[test]`, `#[tokio::test]`, any `#[path::test]`) and an `async fn`, which
  exposed **361** upstream test ids the ledger had never seen. All 361 are
  reconciled as `ported` with the cell or implementation that carries them
  (the driver, wire, streaming, observe, embeddings, operation, serve, vector
  store and provider groups map to near-verbatim cells). The only cluster with
  no dedicated cells was `tests/openai_responses_websocket.rs`'s session-turn
  semantics, so `websocket_script_spec.cr` gained eight cells — the chain from a
  completed turn, no chain after a failed one, a late `response.done` filtered
  per turn (even after the chain is cleared), send-while-in-flight,
  send-after-close and read-before-send — proved non-vacuous by dropping the
  pending-done record (three fail). Manifests: 4,082 port inventory rows and
  1,615 tracked tests; ledger 3,880 ported / 0 missing / 0 partial / 202
  divergences.
- Phase 3 — **the capability families' conformance suite, and the re-base of the
  two items that named a newer upstream**: `spec/crig/client/capability_family_spec.cr`
  builds each family from one configuration with a non-default base URL and
  asserts the encoded payload's route, the configuration's credential header,
  the declared capabilities and that the model still holds the same wire — eight
  cells, proved non-vacuous by mutation (a wrong route or credential fails six).
  The two checklist items that named `Provider`/`Has*`/`BoxedHttpClient` are
  registered as work for the next upstream target with the evidence that the pin
  has none of them (`vendor/rig` grep), because the plan was written against a
  newer `rig-core` than v0.43.0.
- Phase 13 — **the corpus adoption and the release gate; the port closes** (8
  ledger rows, `8 → 0` `missing`; the phase and the v0.43.0 port close):
  `spec/crig/serve/pull_protocol_spec.cr` adopts seven `tests/pull_protocol.rs`
  cells in the port's direct-call model — nested patches and verdicts (the
  innermost answer is what the record holds), a nested denial and an invalid
  patch (the exchange is discarded), a suspended verdict (the record is written
  before it resolves; resuming delivers the replacement and abandoning the
  consumer leaves the record alone, unary and written-stream legs), a unary image
  surviving a stream projection and a layer's replacement, a ready-but-uncollected
  answer, the deferred sink (`the handler dropped its outcome sink without
  answering`, and a closed responder refusing a late resolution), and an
  exhausted non-fused stream (the truncation once, then `Stop`). That last cell
  **found a gap**: `LayerStream` ended silently where upstream reports
  `Err(stream_truncated())`, and could re-decide on a later read; it now runs the
  verdict on the truncation the observer folded, raises it once and marks itself
  ended (upstream's `.fuse()`). `tests/websocket_off_runtime.rs`'s remaining
  cancelled-read cell is an `intentional_divergence` — Crystal has no future to
  drop — with the property stated where the port can hold it (the session's peer
  channel buffers a frame that arrives with no read pending; pinned in
  `websocket_script_spec.cr`). Release: `shard.yml` bumps to `0.43.0`, the
  changelog records the port, `scripts/ensure_parity_plan.sh` validates all three
  manifests (3,721 / 2,467 / 1,254) and
  `scripts/verify_parity_adversarial.sh` passes `crystal spec` (4,165 examples)
  against `cargo test -p rig-core` at the pinned commit.
- Phase 9 — **the OpenAI route-dispatching wire and the dialect hooks** (25
  ledger rows, `33 → 8` `missing`; the phase closes): `wire/route/open_ai_wire.cr`
  is one completion wire over the chat/Responses choice — the route is the
  configuration's override, else the dialect's `model_route` hook, else its
  static default, and `with_strict_tools` reaches both routes while
  `with_tool_result_array_content`/`with_prompt_caching` no-op on Responses and
  `with_tool`/`with_tools`/the instruction placement no-op on chat;
  `open_ai_event.cr` is the union event; `open_ai_decoder.cr` is the adapter that
  narrows a union event to the route's state machine (both routes already decode
  into the same `Out`, so a cross-route event answers `Flow::More` without
  writing — upstream's rule, stated in the port's type system).
  `wire/dialect_hooks.cr` adds `DialectHooks` to `Quirks#hooks`
  (`default_endpoint`, `model_route`, `CompletionEnvelope` over (config, request,
  authenticated headers), `ModalityEnvelope` over (config, finished request));
  `OpenAIConfig#completion` returns the route-dispatching wire,
  `#completion_headers` applies the completion envelope in both encoders and
  `#apply_modality_envelope` in all seven modality wires. Copilot's dialect
  registers all four hooks (`Dialects::COPILOT_HOOKS`, with
  `Copilot.routes_through_responses` shared by the hook and `codex_model?`), so
  its editor envelope, per-model route and token-derived host are the dialect's
  rather than its client's. One mechanism divergence is on record: a hook
  mutates the request's `HTTP::Headers` (after the shared authentication step)
  instead of returning upstream's request builder, and a header the map refuses
  becomes an `EncodeError` where upstream returns the builder error. Coverage:
  `spec/crig/providers/openai/wire/route_spec.cr` (13 cells: upstream's ten
  `wire/route/tests.rs` cells plus route selection, storage and the modality
  envelope) and `route_decoder_spec.cr` (6).
- Phase 8 — **`Model#caching(&book)` and the `CachedContentClient` retirement**
  (2 ledger rows, `55 → 53` `missing`; the phase closes): the same wire over
  `Caching::Transport(T)`, carrying the model's transport, the wire's provider
  configuration, the book and the wire's `thought_replay` — so a `CurrentTurn`
  wire lets the book roll only on the user's own text, the rule its encoder
  already applies. Upstream's `T: Transport<GenerateContent>` bound is the
  call's in the port. The port-only `cachedContents` client (112 lines) and
  `Client#cached_content_client` are gone: `Client#cached_contents` is the one
  cache surface, and the 14 lifecycle cells that pinned the client now pin its
  verbs through the wire, with every asserted value unchanged (paths, `?key=`,
  the validated handle, `updateMask`, the percent-encoded cursor, the delete
  acknowledgement, 403/404 triage). Coverage:
  `spec/crig/providers/gemini/caching/model_caching_spec.cr` (4 cells); the
  caching cells' harness moved to `spec/support/gemini_caching_harness.cr`.
- Phase 9 — **Gemini's GenerateContent wire** (8 ledger rows, `56 → 55`
  `missing`): `Wire::GenerateContent` (`describe` names `gcp.gemini` and both
  span names, `encode` builds the ported body and addresses `:generateContent`
  or `:streamGenerateContent?alt=sse` with the credential in the query, applying
  the cache handle and the thought replay) and `GenerateContentDecoder`
  (`classify` through the shared marker classifier, `decode` with the held
  finish reason and upstream's part merging, `eof` with the truncation and
  empty-reply endings), plus the projection and `with_analysis_only`. The
  completion model now drives the wire, and `to_completion_response`,
  `parse_streaming_choices`, `StreamGenerateContentResponse` and `PartialUsage`
  are deleted with it. Coverage:
  `spec/crig/providers/gemini/wire/{generate_content_spec,generate_content_decoder_spec,generate_content_projection_spec,generate_content_frame_spec}.cr`
  (9 + 30 + 5 + 4 cells). It unblocks Phase 8's two deferred items.
- Phase 9 — **the generate-content decoder's classification** (half of the one
  `missing` Gemini row). `Crig::Providers::Gemini::Wire::GenerateContentFrame`
  answers what a frame is — a **chunk** on any of `candidates`/`usageMetadata`/
  `promptFeedback`/`error`, **metadata** when only `responseId` is present,
  **unmodeled** for other valid JSON, **corrupt** for broken JSON — which is what
  upstream's `GenerateContentDecoder::classify` opens with and what the unary reply
  and the SSE stream share. Cells:
  `spec/crig/providers/gemini/wire/generate_content_frame_spec.cr` (4). The row
  stays `missing` with the remaining halves named in its note: the part merging
  (the merge rule, `GenerateContentFrame.merge`, now landed: consecutive same-kind
  parts append, a signed open run ends, empty unsigned text says nothing) and
  `eof()` — all
  from existing helpers, so still a move, not new logic. **The held finish reason
  landed with it**: `GenerateContentFrame.held?` says STOP, a token ceiling and
  "no reason yet" are held (a hosted-tool round can send an intermediate finish)
  while every other reason ends the reply at once.

- The ledger — **four rows classified, no behavior written** (the honest disposition
  for upstream's own test infrastructure). `driver_adoption.rs`'s three cells test
  the **workspace's source-scanning guards** (`declares_module`,
  `is_test_only_module`, and the relation between `is_policy_home` and
  `is_serde_wall_target`): they police the Rust tree's module layout and its
  raw-parse allowlist, neither of which Crystal has, so they are recorded as
  divergences with that reason rather than ported or left `missing`.
  `out_of_tree_decoder.rs`'s `the_stream_of_an_out_of_tree_wire_is_send_and_static`
  is `partial`: a `Send + 'static` bound is a Rust type-system device; the port's
  decoder contract is structural and its fibers/iterators are not moved between
  threads, so an out-of-tree decoder composes as upstream's does with no bound to
  port.

- The wire layer — **the redaction cell** (1 ledger row):
  `wire/secret/tests.rs::gemini_encoded_debug_redacts_query_without_removing_authentication`
  is ported over the Gemini wire the port actually has (its embedding wire
  authenticates with the same `?key=` the generate-content family uses), asserting
  the credential is on the request where the transport sends it while neither
  `inspect` nor `to_s` renders it — and both still show the method and the path.
  Coverage: `spec/crig/wire/encoded_spec.cr`. It is the last small row before
  Phase 9's two large wire slices.

- Phase 12 — **the inline-execution isolation seam** (1 ledger row, the gap the
  previous slice registered). `ToolDyn#execute` is now the wrapper upstream's
  `Tool::execute` is: it runs the tool against its own dispatch context
  (`ToolContext#for_dispatch`) and accepts the result into the caller's context
  only when the execution finishes. Implementations override
  `execute_in_context` instead (the only one today is `DynamicTool`), so the rule
  holds for every tool rather than one. A raising tool now consumes no inbound
  value, keeps the caller's prior result and keeps its scope — which is what
  `cancelling_inline_execution_preserves_the_callers_context` protects, ported
  with the divergence stated (no future to drop mid-call; the cell states the rule
  the drop guards). Coverage: `spec/crig/tool/context_scope_spec.cr`
  (4 cells), with the tool and serve suites re-run green.

- Phase 12's last small rows — **the scope cell, and an isolation gap it exposed**
  (1 ledger row; one gap registered). Porting
  `tool/context/tests.rs::the_scope_is_not_data` surfaced a missing behavior:
  `ToolContext` had no data-only equality, so two contexts differing only by a
  runtime handle compared unequal, where upstream's derived `PartialEq` compares
  the data. `ToolContext#==`/`#hash` now do that, and the cell also pins the
  durable snapshot's silence about scopes, a nested dispatch keeping them, and
  `clear_scope`. **Registered, not waved through**: upstream runs an inline
  execution against its own dispatch context and accepts the result explicitly, so
  a tool that gives up mid-call leaves the caller's inbound values, prior result
  and scope untouched — this port hands `ToolDyn#execute` the caller's context, so
  a failing tool's writes survive. The work item (Phase 12, `DynamicTool#execute`
  and the other `ToolDyn` implementations) is recorded in `plans/v43.md`, and the
  new spec keeps the accepted-result half that does hold. Coverage:
  `spec/crig/tool/context_scope_spec.cr`.

- Phase 9 — **the legacy Gemini embedding model retired** (the duplicate the
  review named, so the port has one implementation of `batchEmbedContents`
  again). `Gemini::EmbeddingModel` is now a thin wrapper over
  `Wire::Embeddings`: `embed_texts` drives the wire's model, the width table and
  the `768` fallback live in one place, and the hand-rolled request body, its
  `EmbedContentRequest`/`EmbeddingContent`/`EmbeddingContentPart` types and the
  unused `TaskType` are gone. Two behavior changes, both *toward* upstream: the
  batch asks for `output_dimensionality` (upstream's recorded spelling, not the
  legacy camelCase) and sends no `taskType`; failures now surface as the unified
  `ProviderError` the wire raises rather than `Embeddings::EmbeddingError`. The
  client's own doors (`embedding_model`, `embedding_model_with_ndims`, required by
  `Crig::EmbeddingsClient`) stay and return the thin model, so
  `EmbeddingsBuilder`/vector stores are unaffected. The duplicate-sweep ratchet's
  `gemini:batchEmbedContents` entry is gone with it — the allowlist is now empty.

- The port — **the duplicate sweep** (no ledger row; process plus one ratchet
  spec). The Gemini embedding slice landed a second implementation beside a
  legacy client doing the same call, so the guard is now three-part:
  `spec/crig/duplicate_sweep_spec.cr` ratchets the two shapes that can be seen
  mechanically — **a provider wire nothing builds** (a wire landed with no door)
  and **one RPC action served twice by one provider** (`gemini:batchEmbedContents`
  is the one open entry, naming its retirement; `gemini:generateContent` is
  allowlisted as shared, being three different operations over one endpoint) —
  and `docs/resuming.md` gained **step 0: sweep before you write** (read every
  `crystal_refs` file, grep the endpoint action and type name, `chiasmus_search`
  before naming something new, `chiasmus_graph` dead-code after landing, and the
  rule that a second path is never left behind). `AGENTS.md`'s definition of done
  and the `porting-to-crystal` skill carry the same rule, so a session that does
  not read the plan still meets it. The sweeps cannot see a wire that is *built*
  but reachable only from specs — that is what the chiasmus dead-code pass is for,
  and the sweep spec says so.

- Phase 9 — **the review of the Gemini embedding slice, and its fixes** (1 ledger
  row: `client/gemini.rs::func::embedding`). A `chiasmus` review
  (`chiasmus_review` → `chiasmus_graph` → `chiasmus_search` →
  `chiasmus_formalize`/`chiasmus_verify`) found three things, two of them real:

  1. **HIGH — dead code / duplicate implementation.** `chiasmus_graph`'s
     `dead-code` pass listed `describe`/`encode`/`decoder`/`classify`/`decode`
     from the new wire: nothing in production built it, because the legacy
     `Gemini::EmbeddingModel` still hand-rolled the same `batchEmbedContents`
     body (and `chiasmus_search` ranked the two implementations side by side).
     **Fixed** by landing the upstream door the wire was missing —
     `Client#embedding(model, ndims)`, returning
     `Driver::Model(Wire::Embeddings, HttpTransport(Native))` — which also closes
     a `missing` client row. The legacy model's *retirement* stays registered:
     it still serves `embedding_model`, and the two error surfaces differ
     (`EmbeddingError` vs the wire's truncated reply), so it is its own slice.
  2. **MEDIUM — duplicate coverage.** The upstream cell
     `test_embedding_values_deserializes_without_empty_values_field` was already
     ported on 2026-09-30 (`88a35a1`,
     `spec/crig/providers/gemini/embedding_values_spec.cr`, row `ported`), and the
     new spec repeated it. **Fixed** by deleting the repeat and pointing the new
     spec's header at the existing one.
  3. **INFO — boundary, parity.** `chiasmus_verify` (Z3, `boundary-condition`)
     returned `sat` with `caller = 0`: a caller-named width of `0` reaches the
     provider as `output_dimensionality: 0`. Upstream's `ndims.or_else(…)` keeps
     `Some(0)` too, so this is parity rather than a port bug; nothing changed, and
     a caller is expected to pass a positive width.

  The same review, re-run through the **chiasmus MCP tool** over the whole
  session's source diff (24 files, 218 functions, 529 call edges), reports:
  **no call cycles**, **no layer violations**, no surprising edges beyond
  `Driver::Model#perform`'s expected fan-in (it is the second hub at degree 36,
  with `embed_texts` — the legacy duplicate — third at 31), and two **UNSAT**
  formal checks: `Reply#consume`'s scope always ends closed (return, raise or
  break), and no step after a local wire's `End` is ever decoded. The one thing
  that fan-in demands is evidence for the `perform` edit (`payload` path computed
  only for `Wire::Encoded`): the path is read only by `call_routed` (listing),
  which is always an HTTP wire, and the full suite — every provider wire plus the
  cassette replay cells — was green with it.

- Phase 9 — **Gemini's embedding wire** (7 ledger rows), the first Phase 9 slice,
  red first. `Crig::Providers::Gemini::Wire::Embeddings` is
  `POST /v1beta/models/{model}:batchEmbedContents?key=…`: every document carries
  `output_dimensionality`, so the wire resolves the width itself — the caller's,
  else the model's published 3072/768, else 768 for a model this build has never
  heard of (`MODEL_DEFAULT_NDIMS`, which the legacy client model now delegates
  to). `EmbeddingsDecoder` classifies on the `embeddings` marker and writes each
  vector with no document, because the fold pairs the batch back on by position;
  Gemini supplies no usage and no identity, so the driver attaches the raw body.
  `GeminiConfig#embedding(model, ndims)` is the door, as upstream's is. Coverage:
  `spec/crig/providers/gemini/wire/embeddings_spec.cr` (8 cells: a `values`-less
  vector, the published widths, the default/override/unknown-model resolution, the
  descriptor, the recorded batch body, the folded order, and a reply with no
  embeddings as truncated).

- Phase 12 — **the local wire** (6 ledger rows), the phase's last item, red first.
  `Crig::Driver::Local(Operation)` is the pass-through wire: the payload is the
  request, each frame is one `Step` (an event the runtime built, an unmodeled
  payload, or its end), and the transport is the runtime — so a host can serve an
  in-process model without HTTP. `with_capabilities`/`with_id` copy through `dup`
  so a subclass keeps the operation it names, and `describe`/`encode`/`decoder`
  are stated once. **One class per operation**: Crystal resolves an operation's
  parts through a type parameter, so the class is generic, but a wire is reached
  through `W::Op` and a generic cannot alias its own parameter, so each operation
  states a four-line subclass — and the `local_wire` macro writes the in-tree
  free-emit ones (Embedding, Rerank, Transcription, ImageGeneration,
  ImageEmbedding, AudioGeneration, ModelListing, Verify, ContextCache). A
  completion is absent, as upstream refuses it at the type level. Two things the
  port had to state: `Step`'s `Event`/`End` are type parameters (a method
  signature resolves `Operation::Event`, an instance variable's type does not), and
  the driver computes a request path only for an `Encoded` payload. The upstream
  `Guarded` cell now runs over the real wire (and covers the erased handle), which
  retired the hand-written stand-in. Coverage: `spec/crig/driver/local_wire_spec.cr`
  (6 cells) and `spec/crig/driver/validation_spec.cr`.

- Phase 12 — **the effect family behavior** (9 ledger rows), the last code this
  phase owned. `src/crig/effect/family.cr` names the seven families as modules
  over the values that already landed: each answers its `EffectFamily` and the
  pair upstream's `Family` trait declares — `wrap` moves a typed request onto the
  wire, `unwrap` reads the typed answer back out — with `mismatch_report` giving
  upstream's `expected a <family> outcome, the handler answered <family>` as an
  internal failure. `CustomEffect` is the marker a host includes, stating its
  label, its answer decode and its wire form as class methods and a serializer
  (Crystal has neither associated types nor abstract class-level methods); a
  request that cannot serialize is refused at `wrap` with a request-kind report
  naming the label, before any handler or log sees it. `ToolCallRequest` carries
  the name and raw arguments with upstream's two-field wire form, and `Dynamic`
  states "no one family" as `nil`. The three Rust traits (`Family`, `Sealed`,
  `Served`) are `partial` — the device spelled a Crystal way — with their
  behavior here. Coverage:
  `spec/crig/effect/family_spec.cr` (6 cells).

- Phase 12 — **the recorder** (2 ledger rows): `Crig::Serve::Recorder` with
  upstream's method set and `Origin` beside it — the dispatch a nested call came
  from and the stable scope label. The optional half is defaulted the way upstream
  defaults it (`adapter_context`, delivery tracking, `stream_error`), so a recorder
  overrides only what it records. **No implementation ships**, per the packaging
  decision: upstream's two live in `rig-agent`'s bus and `rig-cassette`'s effect
  log. `spec/support/journal_recorder.cr` proves the interface writes the port's
  wire form (`EffectRecord`: key, patched effect, answer, kept transcript, parent,
  scope, published tool output), with `spec/crig/serve/recorder_spec.cr`'s 6 cells
  covering begin→resolve, a kept stream, a patch and a discard, origin/tool output,
  `Origin.default` equality, and the defaulted optional half.

- Phase 12 — **`ensure` as the port's `Drop`** (no ledger row for the mechanism;
  three rows reclassified). `Reply#consume` runs a consuming block and
  closes the reply from `ensure`, so a consumer that returns early, breaks or
  raises ends the writer and records exactly one cancellation — proven by cells
  that raise inside the scope; `Serve.answer(resolver)` abandons a responder whose
  block ends without answering, leaving the reader the established failure. The
  family rows were re-read the same way: `CustomEffect` is now a **generic module**
  (`include CustomEffect(Answer)` extends the class with a typed `decode_answer`,
  and an unstated `self.kind` raises `NotImplementedError` naming the class), and
  `Family`/`Sealed`/`Served` moved from `intentional_divergence` to **`partial`**
  — every behavior they declare is expressible, so they are a device spelled a
  Crystal way, not a gap.

- Phase 12 — **the two dropped-serving cells** (2 ledger rows, characterization):
  `spec/crig/serve/dropped_serving_spec.cr` states what a serving dropped before it
  answers leaves behind — the responder learns nobody waits (`Resolver#closed?`, a
  late `resolve` is `SinkClosed`), the record holds one cancellation and no second
  resolution — and that a layered record resolves exactly once, even when the
  consumer walks away after the fold. Upstream polls a pending future, watches it
  stay pending and drops it; this port answers a `Reply` directly, so each cell
  names that divergence and states the drop explicitly (`Observed#abandon`,
  `Answer#close`, `Reply#close`).

- Phase 12 — **the completion writer** (8 ledger rows), and with it the last piece
  of the serve runtime that *produces* a stream rather than relaying one.
  `Crig::Serve::StreamWriter` writes text, reasoning, whole tool calls and an
  in-band error part by part; `Reply.written` runs the writing block on a fiber
  over an unbuffered `Channel`, which is upstream's co-polled future beside a
  zero-capacity channel, so the consumer's pull paces the writer, `finish` sends
  the folded response last, and the reply ends when the block returns rather than
  when its final item arrives. **Two divergences, both on record**: a consumer
  that stops pulling ends the writer through `Reply#close` (there is no `Drop`),
  and `is_closed` is `closed?` because ameba's predicate rule refuses the prefix.
  `serve_inline`/`serve_inline_with` landed with it — the packaging note that they
  needed a bus was wrong; they build a dispatch (id zero, no stream verdict),
  attach the scopes, ask the erased handler and fold the reply. Red first:
  `spec/crig/serve/writer_spec.cr` (6 cells: the relayed request id and document,
  truncation, a backpressured writer's unpulled final, the writing side outliving
  its final, the parts a writer folds, an in-band error) and
  `spec/crig/serve/serve_inline_spec.cr` (5 cells: a unary answer, the dispatch it
  builds, attached scopes, a streamed reply folded, a layer's denial).

- Phase 12 — **the packaging decisions** (a writing slice; ten ledger rows moved
  from `missing` to `intentional_divergence`, one stale `partial` was re-pointed
  as `ported`, and every Phase 12 row's note now says where its behavior stands).
  The dated section in `plans/v43.md` decides,
  once: no upstream crate becomes a Crystal shard (the namespaces already exist);
  the **completion writer** and the **recorder interface** ship in slices 1 and 2;
  the **effect log's production half**, **`rig-ecs`/bedrock** and the **local
  wire** do not, because their producers are runtimes this port does not have
  (`rig-agent`'s bus, Bevy, the AWS SDK). It also corrects two notes: the
  `serve_inline` helpers need **no** bus (upstream builds a dispatch with id 0
  and folds the reply), and `Reply#into_stream` never needed the writer. The Rust
  family markers (`Family`/`Sealed`/`Served`) are recorded as divergences with
  their behavior assigned to `src/crig/effect/family.cr`. **The stale row was
  `serve/handler.rs::struct::Dispatch`**, whose note still said the runtime scopes
  were a decision: they landed as `Tool::Scopes` over `ScopeBox`/`ScopeOf(V)`, so
  the row is `ported` with `spec/crig/serve/scopes_spec.cr`. No behavior changed
  (three module comments that still described the missing runtime were
  corrected), so the gates are unchanged: 503 linted files, 4,006 examples, 3,721
  ledger items (3,373 / 92 / 80 / 176), no ratchet moved.

- Phase 12 — **the deferred answer** (6 ledger rows), the phase's last registered
  blocker and the one it called a decision: upstream hands an answer to a pending
  handler through a `oneshot` channel, and Crystal has none. What landed is the
  half that is real — `Serve.deferred` answers a `{Resolver, Answer}` pair, the
  responder writes once and the holder reads once, `Resolver#resolve` consumes the
  responder so a second answer raises `SinkClosed`, `closed?` reads whether the
  receiving side gave up, and a responder that vanishes (`abandon`, with the GC
  finalizer as the best-effort `Drop`) leaves the reader the established "dropped
  its outcome sink without answering" failure rather than an empty answer. **The
  awaiting half is not a gap but the divergence already on record**: `HandlerFuture`
  is a boxed future and a synchronous `serve` has nothing to suspend, so a handler
  that cannot answer within its call is driven by its host instead. Coverage:
  `spec/crig/serve/deferred_spec.cr` (5 cells), red first — the first one caught
  that a Crystal resolver has to enforce "consumed" itself, because a Rust
  `resolve(self)` moves the sender and a Crystal object outlives its call.

- Phase 12 — **the observation publication** (no ledger row moved; a behavior
  tightened and two stale notes retired): an *observed* send now publishes instead
  of also being kept as a value. The transport opens the attempt from the exchange's
  context, the reply's status and the projector's facts ride its sink into the
  observation log, and the driver closes it with the ending — so the log is the
  record, as upstream's bus publication makes it. `ObservingTransport#attempts`
  therefore holds only the sends *nobody* observes, and one send is never described
  twice; the cells pin the five facts of a unary observed call in order under one
  operation and one attempt, that a published send leaves nothing behind, that an
  unobserved send publishes nothing, and that `Action::Adapter` round-trips on the
  wire. **Two plan notes were stale and are retired**: the observation-log item said
  `Action` refused `{"action":"adapter"}` on read-back (the variant reads and writes
  it — the cell proves it) and that the adapter half was unported. While narrowing
  the cell, the port's own spec wire turned out to state fewer facts than the OpenAI
  chat wire (no status, no projector), which is why the cells drive the chat wire
  over the HTTP client: a publication cell needs facts to publish. Coverage:
  `spec/crig/observe/adapter_publication_spec.cr` (4 cells), red first.

- Phase 12 — **liveness and the managed-tool contract** (6 ledger rows): a tool
  from a refreshable source can say whether its owner still serves it, and a sink
  installs such tools under generation tokens. `Tool::LivenessFn` is `Proc(Bool)`
  and `DynamicTool#is_live` asks it every time (true without a probe), so a tool
  can disappear between listings without a call failing — inline execution never
  consults it. `ManagedToolToken` is opaque identity equal only to itself, and
  copying it names the same generation (`#dup`/`#clone` return the token).
  **The plan's note that dropping a token retires the tool was wrong** and is
  retired: the token carries no drop rule, the *sink* compares generations, and
  `ManagedToolSink` states its three rules as the contract it is — atomic
  last-registration-wins installs, a dead tool skipped rather than installed, and a
  refresh that changes only the names whose expected generation is still current
  and removes names the source no longer offers. The spec implements one sink to
  pin all three. Two Crystal details are on record: an instance variable cannot
  name the alias (it is resolved before the alias' file loads, so the proc type is
  spelled out), and a spec helper taking a probe takes it as an argument, not a
  block. Coverage: `spec/crig/tool/liveness_and_managed_spec.cr` (7 cells), red
  first.

- Phase 12 — **the memory and retrieve adapters** (7 ledger rows): the last two
  backend families a bus wraps. `MemoryAdapter` serves `load`/`append`/`clear` as
  `MemoryOutcome` answers under the bare `memory` key or `memory:<label>`, generic
  over the backend because the bus only needs the three calls; `RetrieveAdapter`
  serves `top_n` as scored documents and `top_n_ids` as ids under `retrieve` or
  `retrieve:<label>`. **The id-only arm found a gap in a trait**: the port's
  `VectorStoreIndex` stated only the scored search, so `top_n_ids` is now part of
  it — upstream's trait has both, and the retrieval effect serves both. The cell
  also pins that a `clear` reaches the backend rather than only the answer. The
  spec's index is a scripted `VectorStoreIndex`, so both arms are read without an
  embedding model. Coverage:
  `spec/crig/serve/memory_and_retrieve_adapters_spec.cr` (7 cells), red first.

- Phase 12 — **the tool adapters** (8 ledger rows): a tool is a handler.
  `ToolAdapter` wraps the port's erasure (`ToolDyn`) under `tool:<name>`, serves a
  tool call with the context the dispatch lends — `Serve.dispatch_context` gives
  the caller's inbound values via `for_dispatch` and attaches every dispatch
  scope — and hands what the tool published back through
  `Serve.publish(dispatch, context)` into the dispatch's `PublishedContext`, so a
  result is data and never a runtime handle. A dispatch naming *another* tool is
  an `internal` report, because key routing must not run a tool the handler was
  not bound to, and a tool that raises answers as a *failed tool result* rather
  than a failed dispatch, which is what a consumer can read.
  `ToolAdapter.retrievable` carries the embedding description and states its
  constraint at compile time (upstream's `Result` over a serialization failure has
  no counterpart here — the context is already JSON). `ToolFn` is the
  runtime-defined handler: `ToolCallback` is its block, served with the same
  context and publishing the same way. Coverage:
  `spec/crig/serve/tool_adapter_spec.cr` (8 cells), red first — validated through
  the full suite, because a single-file run hits the codegen bug the porting notes
  already describe.

- Phase 12 — **the dispatch scopes** (10 ledger rows): the runtime handles a
  driver lends to one call. `Tool::Scopes` is the set, `Dispatch#with_scope`
  attaches one and `#for_inner` shares them, and a tool call is lent them through
  `ToolContext#with_scope(s)`/`#scope(T)`/`#clear_scope`; `Tool::PublishedContext`
  is the recorder a driver shares with its sink — `publish` drops the handles first
  so a record never holds a runtime handle, `take` consumes it, and a second
  publish replaces the first; `ToolContext#with_result_context` restores durable
  output while keeping the dispatch's inbound values. **The registered blocker was
  wrong, and the cells found the real shape**: Crystal forbids an *instance
  variable* typed `Object` or `Reference` (an `Array(Object)` local is fine), so
  each handle travels in an abstract `ScopeBox` whose `ScopeOf(V)` keeps the value
  at its own type and whose `value : Object` is only a *method* return. That
  expresses upstream's `Vec<Arc<dyn Any>>` + downcast faithfully: any host type
  attaches without a registry, the first handle of a type is the one read, and an
  unattached type is a miss. The stale "needs a typed slot like
  `ToolContext`'s map" note is retired from the plan, the chunk table and this
  block. Coverage: `spec/crig/serve/scopes_spec.cr` (8 cells), red first.

- Phase 12 — **the layer vocabulary** (7 ledger rows: `Decision`, `Verdict`,
  `Intercept`, `Layer`, `Decision.deny` twice, `decisions_and_verdicts_are_data`):
  host policy around a handler. A `Layer` is a `Serve` whose descriptor is the
  inner's with the layer's name **outermost first**, so `handler.layered(a).layered(b)`
  runs `b.before` first and `a.after` first. `before` returns `Decision` — serve,
  patch the effect, or deny — and a patch is validated *before* dispatch: a family
  change or a tool-target change is an `internal` report naming both sides and
  never reaches the handler (arguments may be patched). A denial discards the
  record and answers with its report; the cell pins that a `denied` and a
  `cancelled` denial each travel as given. `after` returns `Verdict` — keep, or
  replace — and a replacement leaves the handler's own answer in the record while
  `Dispatch#replaced_by` names the layer the consumer's answer came from. Over a
  streaming dispatch the layer decides through `LayerStream` when the fold
  arrives, so the events are already delivered: a kept answer changes nothing, a
  replaced *failure* raises after the events (the terminal item is what it
  replaces, as upstream replaces that item), and a replaced *answer* becomes the
  `internal` report saying it cannot follow events already delivered. Both value
  types carry upstream's tagged wire forms, with a payload's fields beside the
  tag. `a_dropped_layer_resolves_its_record_exactly_once` stays registered: it
  needs the deferred-answer machinery (`Resolver`), not the layer. Coverage:
  `spec/crig/serve/layer_spec.cr` (13 cells), red first.

- Phase 12 — **the registry's handler door** (7 ledger rows: `completion_handler`
  and the six `registry/tests.rs` cells, one of them a row that had claimed more
  than it covered): a stored configuration or reference now becomes a *handler* a
  host can register — `ProviderConfig#completion_handler(label, model, http)` is
  the model door wrapped in `CompletionModelAdapter`, erased, and it fails where
  the model door does. The five cells around it pinned the rest of what a stored
  document carries: both doors of a dual-format vendor resolve to their own
  endpoint and dialect, the Responses preamble lands in `instructions` or, when
  the document says `input_system_messages`, as a `system` item in `input`, and
  an Anthropic document's `version`/`betas` reach `anthropic-version` and the
  joined `anthropic-beta` beside the rehydrated `x-api-key`. **The Copilot cell
  found a real gap and closed it**: the port kept token-derived routing in the
  Copilot *client*, so a registry preset could never reach the account's host.
  `Dialect#default_endpoint` is now ported (upstream's hook), `OpenAIConfig.with_key`
  consults it, Copilot's dialect states the derivation, and
  `Copilot.base_url_from_token` moved to the module function upstream has.
  Coverage: `spec/crig/providers/registry/handler_door_spec.cr` (6 cells), red
  first.

- Phase 12 — **the model adapters** (2 ledger rows, plus the erased model's row
  rewritten): a model is a handler. Upstream has one generic
  `ModelAdapter<Op>` with an impl per operation; Crystal states the three as
  `CompletionModelAdapter`, `EmbeddingModelAdapter` and `RerankModelAdapter`,
  because a generic type resolves no `Op::Response` in a signature. Each wraps an
  erased `Driver::DynModel` under a label, advertises the family descriptor with
  the capability snapshot the model reports (`model:`/`embed:`/`rerank:<label>`),
  answers its own family, and refuses another with `Serve.wrong_family` (a
  `handler_unavailable` report naming both). The completion adapter hands the
  dispatch's provider context to `call_observed`/`stream_observed` — the cell
  drives a real attempt and reads the facts off the observation log, so a
  dispatch's context reaches the driver instead of being dropped — and answers a
  streaming dispatch with the model's relay; the embedding adapter refuses images
  (a wire embeds one modality); the rerank adapter maps the bus's request onto the
  operation's. **The slice turned up a compiler bug worth more than the feature**:
  Crystal 1.22.3's codegen aborts (`BUG: ... has no type`) on virtual dispatch
  over the erased boxes and on some generic-iterator and nilable-struct-condition
  shapes, so `ErasedModel` and `ErasedStream` became boxes of proc calls (no
  dispatch to get wrong), `RelayIterator` became the concrete `RelayedIterator`,
  and the porting notes now say to diagnose a red spec with the whole suite, never
  a single file. Coverage: `spec/crig/serve/completion_model_adapter_spec.cr` (6
  cells), `spec/crig/serve/embedding_model_adapter_spec.cr` (4),
  `spec/crig/serve/rerank_model_adapter_spec.cr` (3), red first.

- Phase 12 — **the handler runtime with the reply observer** (17 ledger rows: 16
  `ported`, and `HandlerFuture` now a documented `intentional_divergence`): a
  handler's interface and its erasure, plus the recording that runs between them.
  `Serve` is `descriptor` + `serve(kind, dispatch) -> Reply`, `Handler` is its
  erased half, `HandlerErased` is upstream's blanket impl (serve, then hand the
  reply to `Reply#observed`), and `ErasedHandler` is the box a dispatcher holds —
  itself a `Serve`, so it can be registered or re-erased. The observer is
  `Observe` + `Observed` (told once; `#abandon`/`finalize` is upstream's `Drop`
  cancellation) with `ObservedStream` recording each item and the answer the
  terminal carries, and `Dispatch` gained `#with_observer` (the observer's
  provider context, explicit-over-run), `#taken_observed`, `#discard`,
  `#patched` and the folded slot `#for_inner` forwards. `Reply#into_stream` and
  `Operation::Completion.events_of` landed so a handler's stream can be observed
  at all, with `RefusedStream` standing for upstream's one-`Err` stream (the port
  raises). **Two divergences on record**: `serve` answers a `Reply` directly
  (Crystal has no futures, so `HandlerFuture` has no counterpart) and the family
  is the descriptor's rather than an associated type. **The re-emission cell
  caught a real gap**: `Turn#write_call` dropped a dual call id, so
  `CallDraft#call_id` now keeps it. Coverage:
  `spec/crig/serve/erased_handler_spec.cr` (8 cells, including the 6-shape
  observer-invisibility matrix), `spec/crig/serve/observe_spec.cr` (10 cells,
  including the two upstream dispatch-context cells),
  `spec/crig/serve/reply_spec.cr` (5 more cells) and
  `spec/crig/operation/completion_events_spec.cr` (2 cells), red first.

- Phase 12 — **`Reply`**, the serve layer's second value (7 ledger rows: six
  `ported`, `Reply` itself `partial`): a handler's answer is either a unary
  outcome — an `Outcome` or the `ErrorReport` of a setup failure, the union
  `EffectRecord` already uses — or an owned stream of the reply's relays, which a
  relay-shaped handle is handed on as unchanged and a typed driver stream reaches
  through the existing `Streamed#into_relay`, so nothing is re-wrapped.
  `into_outcome` folds a stream to its first outcome and reports a stream that
  ended without one as **truncated** (`Serve.stream_truncated`, kind `response`,
  retryable), never as an empty answer; `StreamTap` yields that outcome once and
  nothing after it. **The failure decision is named in the cell**: a stream's
  in-band failure is *not* stored, because the port's relays raise it when the
  item is pulled, so the stream arm holds only items and the fold turns the raise
  into the report a caller reads — upstream's tap yields the first error item,
  which is the same answer through the port's vocabulary. Upstream's crate-private
  `folded_outcome` is `into_outcome(folded = nil)` here (Crystal has no crate
  visibility a spec or another file could call), reading the `Folded` slot a
  layer's tap writes; a stream whose tap wrote nothing is truncated even when its
  terminal arrived, which is what makes the slot load-bearing. A failure that
  carries no report at all crosses the fold as an `internal` one instead of
  escaping it. Coverage: `spec/crig/serve/reply_spec.cr` (10 cells), red first.

- Phase 12 — **`Dispatch`**, the serve layer's first value (6 ledger rows, one
  `partial`): the context for one effect — the id, whether the consumer asked for
  a stream, the provider observation context with its **explicit-over-run**
  precedence, and the shared slot a layer's replacement verdict is named in, so a
  verdict taken inside the layers is visible to the driver that built the
  dispatch. `#for_inner` forwards all of it. **Scopes are not here and the reason
  is on record**: upstream holds `Arc<dyn Any>` and downcasts; Crystal can type
  neither an ivar nor an array with `Object`, so a runtime scope needs a typed
  slot like the port's own `ToolContext` map — a decision, registered in
  `plans/v43.md`, not a transcription. The reply observer and the folded tap wait
  for `Reply`. Coverage: `spec/crig/serve/dispatch_spec.cr` (3 cells), red first.

- Phase 12 — **the row algebra's rows re-pointed** (16 ledger rows), and one new
  cell. The row algebra landed early in this phase, but its per-`func` rows and
  four of its cells still said `missing` — the ledger's `missing` bucket at 198
  was hiding finished work, which is exactly what the plan warns a fresh session
  not to trust. Each row was checked against the port's code and specs rather
  than assumed: the ten table questions (`insert` reporting what it displaced,
  `insert_if_absent` keeping a present key, `remove`, `get`, `contains_key?`,
  `keys`/`iter` in key order, `len`, `empty?`, `new`) now have one cell that
  drives them all — added this commit, since the existing cells only reached them
  through `subset_of?`/`diff`/serialization — and `is_subset_of`/`diff` name the
  cells that already covered them. Four upstream tests move to `ported` with the
  port's cell that mirrors each. Coverage: `spec/crig/effect/row_spec.cr`
  (5 cells now), the new one green on first run because it characterizes behavior
  that had already landed.

- Phase 12 — **the provider registry's model door** (4 ledger rows): a stored
  configuration or reference becomes a running model —
  `ProviderConfig#completion_model(model, http)` builds each format's own wire
  over `Driver::HttpTransport` and erases it, `ProviderRef#completion_model`
  reads the reference's credential from the environment, and
  `#completion_model_with` takes the caller's. Two Crystal-specific shapes: one
  erased-model overload **per wire**, because a union of wires resolves no `Op`
  (`completion(model)` returns `ChatWire | Responses`), and `ProviderConfig` had
  to gain `api_key_env` so a configuration outside the catalog can name the
  variable its credential comes from. **Gemini's branch states the gap** rather
  than returning a model that cannot send: its generate-content wire is Phase 9's
  deferred work. Coverage:
  `spec/crig/providers/registry/live_half_spec.cr` (5 cells, driven end to end
  through a recording client — the endpoint and the credential come off the
  request), red first. The **handler door** (`completion_handler`) is next: it
  needs `serve`'s `ErasedHandler`/`ModelAdapter`, and the five
  `registry/tests.rs` cells ride that.

- Phase 12 — **closing a streamed attempt** (2 ledger rows), which finishes the
  observation seam: the driver hands the reply its `AdapterContext`, and
  `Streaming::Streamed` closes the attempt with how the reply actually ended —
  `terminal` when the provider's terminal record arrived, `eof { after }` when the
  transport ran out first, and the failure's own ending for an in-band error. Two
  details are load-bearing: **a truncated reply is an EOF, not a failure** (the
  send completed; the provider just never ended its reply), and the EOF's count is
  the frames the reply really read, never a guess. `AdapterContext#finish` is
  idempotent, so the first path to the end closes the attempt and a second
  `finish` is the same closed reply. `AdapterEnding.for(error)` states the
  failure mapping once, for a provider error and for anything else. Coverage:
  `spec/crig/driver/observed_stream_spec.cr` (4 cells), red first; both
  `stream_observed` rows are `ported` now.

- Phase 12 — **the driver's observation seam** (5 ledger rows): an observed call
  now names an `AdapterContext` **per call** instead of per transport. The context
  rides `Wire::Exchange` — upstream's second exchange field, which the port had
  documented as "not ported yet" — so an `Observe::ObservingTransport` opens the
  attempt from it, mirrors the reply's status and the projector's facts through
  its sink (the value record and the observation log both, one sink), and the
  **driver closes** the attempt: `decoded` on success, an `error` ending carrying
  the failure's boundary, kind, status and retry verdict otherwise, encode
  failures included. `AdapterContext#finish` stays silent when its transport
  never observed the send, which is what upstream's uninstalled slot does. Both
  `DynModel#call_observed` and `Driver::Model#call_observed` record the same
  facts (the spec drives both). The **streamed** observed call opens and records
  its attempt but does not close it — a streamed reply ends after the driver has
  returned it — so `stream_observed` stays `partial` with that reason and the
  next slice is named. Coverage: `spec/crig/driver/observed_call_spec.cr` (4
  cells), red first.

- Phase 12 — **`DynModel`, the erased model** (13 ledger rows): a handle over one
  operation whose wire and transport are gone, so a consumer can hold models of
  different providers in one collection and drive them through one type —
  `name`, `id`, `capabilities`, `call`, `stream`, built by `Model#erase`. The
  design was smaller than the plan's earlier note implied, and worth writing
  down because the next erasure copies it: an **`ErasedModel(Request, Response,
  Stream)`** abstract class holds the two calls, a **`ModelErased(W, T, …)`**
  adapter forwards to `Driver::Model` so erasure changes nothing the caller
  reads, and a second box — **`ErasedStream(E, Response)`** with `next_item` and
  `finish` — erases the reply's `Op`/`Event`/`End`/`Fold` parts, which upstream
  gets for free from `Streamed<Op>`. Two port-specific notes: the driver's
  **synchronous fold** means the erased interface states `call` and `stream`
  separately rather than one `open(mode)` (upstream returns a `Streamed` it
  finishes immediately for the unary case), and `erase` must be written in a
  method body because `W::Op::Request` resolves nowhere else — binding a type to
  a local and using it as a generic argument does not parse. Its three callable
  cells are ported; the fourth (a call outliving a borrowed prompt) is a
  borrow-checker fact Crystal states as value semantics, and the cell says so.
  Coverage: `spec/crig/driver/dyn_model_spec.cr` (4 cells), red first.
  **Still missing from the item**: `call_observed`/`stream_observed`, which wait
  on a driver observation seam that does not exist yet (registered above).

- Phase 12 — **`AdapterContext`** (10 ledger rows), the live half of the
  provider-boundary story and the last piece of the observation vocabulary: the
  witness-bound context whose `begin` allocates the next send ordinal and records
  `started` under a credential-free route, whose `for_host_attempt` shares the
  witness, the operation and the **send counter** while keeping its own subject
  and host ordinal (so a concurrent retry cannot relabel an in-flight fact —
  the spec pins the six `(send, host)` pairs), and whose allocation **stops
  rather than wrapping**: the last ordinal is usable, says
  `identity_exhausted`, and the next `begin` returns nothing instead of reusing
  an id. An attempt closes once, records a `dropped` ending when the caller
  never closed it, and suppresses a repeated identical response. Two details are
  named rather than hidden: `#abandon` is the explicit close (Crystal's GC
  finalizer is only the best-effort equivalent of upstream's `Drop`), and
  `#with_last_ordinal` states the counter position upstream's spec reaches into.
  All five `observe/adapter/tests.rs` cells are ported, including the
  `context_is_not_part_of_serialized_completion_requests` rule and the
  diagnostic-scrub comparison. Coverage:
  `spec/crig/observe/adapter_context_spec.cr` (6 cells), red first. Next: the
  erased model and the local wire.

- Phase 12 — **the provider-boundary fact** (7 ledger rows), which closes
  `Action`'s last variant and the promise the observation log left open:
  `AdapterObservation` (the event-carrying fact with its `operation`, one-based
  `attempt`, independent `host_attempt` and `analysis`), `AdapterAnalysis` (the
  volatile diagnostics a comparison **strips**, while the correlation it keeps is
  what makes two traces differ), `AdapterEnding` (the `ending`-tagged closing
  vocabulary — decoded, terminal, dropped, eof, partial_frame, and a failure that
  states its boundary, kind, status and retry verdict, with `status` written even
  when the failure reported none). `AdapterEvent` was only half-ported: it carried
  the three projector kinds the wires emit and nothing else, so it gained
  upstream's other six (`started`, `response`, `transport_eof`, `finished`,
  `corrupt`, `identity_exhausted`) and a wire form, and `AdapterVerdict`/
  `AdapterUsage` gained theirs so the event can carry them. Two ameba complexity
  ceilings were met by splitting the writers per kind rather than disabling the
  rule. Coverage: `spec/crig/observe/adapter_observation_spec.cr` (10 cells), red
  first. Next: `AdapterContext` and the five `observe/adapter/tests.rs` cells.

- Phase 12 — **the observation log** (43 ledger rows, the largest single slice of
  the phase): `Observation` (sequence, subject, stage, emitter, action, and a
  host-clock measurement), `Subject` (six optional fields, because a fact exists
  before an effect has an id and a run-level fact has no effect at all),
  `Action` (eleven of upstream's twelve variants), `OutcomeSummary`,
  `ObservationTrace`, `ObservationLog` and the `Clock`/`Witness`/`HostAction`
  traits, plus the trace comparison upstream keeps in `test_utils`
  (`Comparison`/`Divergence`/`compare`, placed in `spec/support/` as the cassette
  replay half is). The three properties worth naming: a **capture** keeps the
  first facts and counts the rest dropped while a **ring** keeps the last and
  counts evictions — the spec's six-row table drives both across the capacity
  boundary — `#drain` takes what is kept while the session and the sequence
  continue, and a later fact **reopens a finalized capture even when the fact
  itself is dropped**. All eight upstream `observe/tests.rs` cells are ported.
  Two things were resolved rather than transcribed: `Action`'s **`Adapter`
  variant is deferred** (the port reads a provider-boundary attempt as a value,
  not a bus event, so `{"action":"adapter"}` is refused on read-back rather than
  read as something it is not), and instantiating `Observation.from_json`
  exposed a **latent `raise` parse bug** in `Emitter.new(pull)`/`Reason.new(pull)`
  (`x || raise E.new(a, b)` parses as `raise(E.new(a), b)`) that had never been
  compiled because nothing called them. Coverage:
  `spec/crig/observe/observation_log_spec.cr` (9 cells), red first. Next: the
  adapter half, which unblocks `Action`'s last variant.

- Phase 12 — **the two descriptors' tagged serde** (3 ledger rows), which
  completes the bus's DTOs: `FamilyDescriptor` (tagged `family`, a named field
  per variant) and `HandlerDescriptor` (key, family, and a layer stack omitted
  when empty). Two shape rules do the work: a tool's `embedding` and an embedding
  model's `dims` are the fields **omitted when absent** — a family that declares
  no dimension says nothing rather than `null` — while every other field is
  written; and `Memory`/`Retrieve` carry **no field at all**, so their whole
  descriptor is the tag. `ProviderCapabilities` landed with them as the
  completion variant's second field, and its serde states the same distinction
  once more: `composes_native_output_with_tools` is always written (a stated
  default, not an absence) while `rejects_forced_tool_choice` is omitted when
  false. The `to_json` tripped ameba's complexity ceiling at 15/12 and was split
  into one writer per family rather than disabled. Coverage:
  `spec/crig/effect/descriptor_wire_spec.cr` (9 cells), red first. Next: the
  observation log (48 rows).

- Phase 12 — **`EffectRecord`** (3 ledger rows), the first piece that is *about*
  a dispatch rather than a value: the request paired with its answer under one
  `EffectId`, a `HandlerKey`, the published `tool_output`, an optional kept
  transcript, a parent id and a scope. Its three wire rules come straight from
  upstream's attributes and all three are pinned: `tool_output` is a **required**
  key — explicit `null` records "nothing published", an omitted key is refused,
  because omission cannot establish whether an older recorder lost output —
  `events`/`parent`/`scope` are written only when they carry something, and the
  answer is serde's externally tagged `Result` (`{"Ok": …}` / `{"Err": …}`),
  which the port reads into an `Outcome | ErrorReport` union and refuses any
  other arm. It needed `ToolResultContext`, which landed with it: the durable
  snapshot of what a tool published (transparent slot document, keys held in the
  order a `BTreeMap` holds them, no inbound credentials or runtime scopes) plus
  the `ToolContext#result_context` producer, which closes a gap the ledger had
  registered. Coverage: `spec/crig/effect/effect_record_spec.cr` (9 cells), red
  first. Next: `FamilyDescriptor`/`HandlerDescriptor`'s tagged serde.

- Phase 12 — **`EffectKind`** (5 ledger rows), which completes both halves of
  the bus's vocabulary: a dispatch can now state a request and name its answer.
  Tagged `effect` with a named field per variant — a completion's `request` and
  `stream`, a tool call's `name` and `args` (its context stays off the wire), the
  four family payloads, and a custom effect's `kind` and `payload` — with the
  three questions upstream asks of every kind: `#family`, `#name` (a custom
  effect's own label, every other kind its family's, which is why a tool call
  names itself `tool_call` and a custom effect never names itself `custom`) and
  `#streams?` (true only for a streaming completion). A read-back requires every
  field its variant declares — including `stream`, where a `false` is a value and
  not an absence. Coverage: `spec/crig/effect/effect_kind_spec.cr` (5 cells), red
  first, porting upstream's `every_kind_round_trips_and_names_itself`,
  `custom_kind_label_is_a_plain_string_on_the_wire` and
  `retrieve_queries_round_trip`. Next: `EffectRecord`.

- Phase 12 — **`CompletionRequest`'s wire form**, the last prerequisite of
  `EffectKind`, and **two shapes it sits on**. The request is upstream's derived
  field set (`model`, `chat_history`, `documents`, `tools`, `temperature`,
  `max_tokens`, `tool_choice`, `additional_params`, `output_schema`), every field
  written and null where absent, with a read-back that requires every field as
  upstream's serde does. Two shape decisions were resolved rather than
  transcribed: the port's `preamble` and `provider_tools` are **not upstream
  fields** (a provider-hosted tool travels inside `additional_params.tools`), so
  they stay off the wire and a read-back starts without them; and `ToolChoice`'s
  `{"type":…}` shape — which the port wrote as `to_json` and which is a
  *provider* encoding, not the type's serde — is renamed `to_provider_json`, so
  `to_json` can be upstream's externally tagged spelling (`"auto"`,
  `{"specific":{"function_names":[…]}}`, with an unknown bare name refused). A
  third divergence fell out of the first: `Document`'s metadata was nested under
  an `additional_props` key where upstream **flattens** it into the document; no
  cell pinned the nested shape, so it now flattens. Coverage:
  `spec/crig/completion/completion_request_wire_spec.cr` (10 cells), red first.
  Next: `EffectKind` — the three accessors and the plain-string `Custom` label —
  then `EffectRecord`.

- Phase 12 — **`RetrieveQuery`, and the vector-search wire it needed** (3 ledger
  rows): the retrieval request (`query`-tagged `top_n`/`top_n_ids` with the search
  under `req`) plus the two wire forms it sits on — `VectorSearchRequest` (every
  field written, null where absent, a field the document carries as `null` read
  back as absent, which is an `Option`'s reading) and **`Filter`, whose document
  shape was the port's own invention**. Upstream's filter serde is externally
  tagged with tuple variants (`{"eq": ["key", value]}`, `{"and": [lhs, rhs]}`);
  the port read `{"kind":"eq", …}` — a shape no cell pinned and no caller beyond
  the in-memory store's argument document, so it is **retired rather than kept
  beside a second contract**: upstream's shape is now the type's one wire form,
  in both directions, and the store's argument document follows it. Coverage:
  `spec/crig/effect/retrieve_query_spec.cr` (3 cells) and
  `spec/crig/vector_store/request_wire_spec.cr` (7 cells), red first. Next:
  `CompletionRequest`'s wire form — with its two recorded decisions (the port's
  `preamble`/`provider_tools` stay off the wire, and `ToolChoice` needs its
  provider encoding renamed before `to_json` can be the type's serde) — then
  `EffectKind` and `EffectRecord`.

- Phase 12 — **three of the bus's request payloads** (3 ledger rows):
  `EmbedInputs` (`modality`-tagged with the inputs under `inputs` — texts or
  image byte lists, with an unknown modality and a payload without its inputs
  both refused rather than read as an empty request), `RerankRequest` (the query
  plus the documents in input order) and `MemoryOp` (`op`-tagged, naming the
  conversation every variant carries and the messages only an append does, with
  an unknown op and a messageless append refused). They are the last payloads
  with no prerequisite; `RetrieveQuery` waits on the vector-search wire and
  `EffectKind::Completion` on `CompletionRequest`'s. Coverage:
  `spec/crig/effect/request_payloads_spec.cr` (10 cells), red first. Next:
  `RetrieveQuery` and the decision its `Filter` needs — upstream's is externally
  tagged with tuple variants while the port's `from_json_value` is the in-memory
  store's caller-facing argument format.

- Phase 12 — **`Outcome`, and the answer half of the bus is complete**: the
  tagged answer over all seven families, plus the **decision** it needed on
  record. Upstream's tag carries no `content`, so a *newtype* payload is
  flattened **beside** the tag (`{"outcome":"completion",…}`,
  `…"modality"…`, `…"memory"…`, `…"retrieved"…`) while a *struct* variant nests
  under its field (`result`, `payload`); a read-back strips the tag and hands the
  rest to the payload's own reader, so five payload types grew a `write_fields`
  beside their `to_json` (one writer, two envelopes) instead of a second copy of
  each shape. **The decision:** upstream's `Outcome::Completion` is not generic
  because its `raw` is a `serde_json::Value`; the port's `CompletionResponse(T)`
  is generic only to keep a typed raw payload, so the erased form is
  `CompletionResponse(JSON::Any)` — the instantiation `WireResponseMetadata`
  already takes — and a typed response crosses the bus through `#erased`, read
  back by `Crig::Completion.erased_response`. `CompletionResponse` gained the wire
  form that implies (upstream's field set, `provider_request_id` the only field
  dropped when absent, the transport's headers and raw body off the wire), and
  the three types that carry it moved to
  `src/crig/completion/completion_response.cr` rather than growing the monolith.
  Two rules the read-back had to state: the finish reason reconciles with the
  choice, and an empty identifier is no identifier (upstream `reported`). That
  last one exposed a real gap: `FinishReason`'s serde wrote a provider spelling
  **bare** where upstream writes `{"other": <spelling>}` — no caller existed, so
  it now matches upstream and refuses an unknown bare name. Coverage:
  `spec/crig/effect/outcome_spec.cr` (8 cells, including a faithful
  `every_outcome_round_trips` over all thirteen answers), red first. Next:
  `EffectKind` and the family request payloads, then `EffectRecord`.

- Phase 12 — **the tool result's wire form** (`ToolResult`, the bus's
  `Outcome::ToolResult` payload), and it brought a failure's own shape with it:
  upstream's serde is `#[serde(transparent)]` over a private disposition tagged
  `status`/`value`, so the result *is* the `{status, value}` envelope — the output
  for a success or skip, the whole `ToolExecutionErrorRepr` otherwise (every field
  but the source, which is live process state and does not cross a wire; `retryable`,
  `code` and `http_status` written as null rather than dropped). Two details are
  load-bearing: **the tag is not the telemetry status** — a refusal reports
  `denied` from `status_name` and `refused` on the wire — and **a read-back takes
  its disposition from the tag**, not from the payload's refusal flag, so a payload
  that says `error` stays an execution error. A failure built without an explicit
  presentation writes its message as the model-visible output, which is upstream's
  constructor invariant. Coverage: `spec/crig/tool/result_wire_spec.cr` (8 cells,
  including a faithful port of upstream's
  `tool_result_wire_form_keeps_status_and_error_fields_but_not_source`), red
  first. The two ledger rows that gate said `missing` while the port already
  covered them (`tool_output_rejects_an_empty_wire_list` and this one) now say
  `ported`. Next: `Outcome`, which alone still needs the decision on how a
  normalized `CompletionResponse(T)` crosses the bus, and `CompletionResponse`'s
  wire form.

- Phase 12 — **the tool output's wire form** (`ToolOutput`, which the bus's
  `Outcome::ToolResult` sits on). Upstream's serde is custom in both directions:
  the output *is* its content list with no wrapper, and a read-back goes through
  the constructor, so an empty list is refused at the boundary exactly as at
  construction. The port had no `to_json` at all. Coverage:
  `spec/crig/tool/output_wire_spec.cr` (4 cells — one item, every item in order,
  the read-back, and the empty-list refusal), red first. Next: `ToolResult`'s own
  shape (`{status, value}` over this), then `Outcome`, which still needs the
  erased-response decision and `CompletionResponse`'s wire form.

- Phase 12 — **the rerank reply's wire form** (`RerankResponse`, the bus's
  `Outcome::Reranked` payload). Like the embedding replies, the port's type
  carried a `raw` and a stamp but no serialization, so the shape landed with
  upstream's rules: `model` written even when absent, the two request ids and a
  null `raw` omitted, the usage reporting only the counters the provider sent,
  and a read-back restoring every field. Coverage:
  `spec/crig/rerank_response_wire_spec.cr` (3 cells), red first. `Outcome` still
  needs one decision — how a normalized `CompletionResponse(T)` crosses the bus —
  and two more payload wire forms (`tool::ToolResult` and that completion
  response); `EffectRecord` then waits on `EffectKind`, the request half.

- Phase 12 — **the embedding answer** (`EmbedOutputs`, plus the wire form of the
  two reply types it carries). `EmbedOutputs` is the `modality`-tagged answer to
  an embedding request: text embeddings or image embeddings, nested under
  `response`, never both, in both directions. It could not land alone — the
  port's `Embeddings::EmbeddingResponse` and `ImageEmbeddingResponse` carried a
  `raw` and a stamp but **no serialization** — so upstream's field set landed
  with it: `model` is written even when absent (upstream's `#[serde(default)]`
  without `skip_serializing_if`, so a reader always finds the key), the two
  request ids and a null `raw` are omitted, and the usage block reports only the
  counters the provider sent. Coverage: `spec/crig/effect/embed_outputs_spec.cr`
  (7 cells — the field set, the read-back, the raw payload, the image reply's
  same shape, and each modality's tag), red first. Next: `Outcome`, which alone
  still needs a decision on how a normalized `CompletionResponse(T)` crosses the
  bus.

- Phase 12 — **two answer payloads** (2 more bus rows): `RetrievedDocuments`
  (`retrieved`-tagged, a scored answer carrying `(score, id, document)` triples
  and an id answer `(score, id)` pairs — the tuple is what the wire spells, so
  the port keeps it) and `MemoryOutcome` (`memory`-tagged
  loaded/appended/cleared, where only a load carries a payload and a load
  without its messages is refused rather than read as an empty history). Both
  read their own wire shapes back. Coverage:
  `spec/crig/effect/outcome_payloads_spec.cr` (5 cells), red first. Next:
  `EmbedOutputs`, which needs `Embeddings::EmbeddingResponse`'s wire form first.

- Phase 12 — **the delivery vocabulary** (3 more bus rows): `EffectId` — the
  identity of one dispatch, transparent on the wire as the bare number, ordered so
  a replayer can order a restored log again, and rendered `effect:<n>` in a
  message — plus `Delivery` and `DeliveryKind`, the `delivery`-tagged
  outcome/cancelled/stream transitions a scheduled consumer observes, with the
  item count only the stream variant carries (a stream delivery without its count
  is refused rather than defaulted). Coverage: `spec/crig/effect/delivery_spec.cr`
  — upstream's `effect_id_is_transparent_and_ordered` and both wire directions,
  red first. **The outcome payloads did not come with it**: `EmbedOutputs` needs
  `Embeddings::EmbeddingResponse`'s wire form (the port's carries a `raw` and a
  stamp but no serialization), and `Outcome` needs a decision on how a normalized
  `CompletionResponse(T)` — generic here, holding its raw reply — crosses a bus
  whose upstream form is not generic. Both are recorded in `plans/v43.md`'s
  effect-bus item with their next steps.

- Phase 12 — **the effect row algebra**, the bus item's first buildable piece
  (9 ledger rows: `EffectFamily`, `EmbedModality`, `FamilyDescriptor`,
  `HandlerDescriptor`, `ToolEmbeddingDescriptor`, `EffectRow`, `RowGap`,
  `RowDiff` and `EffectRow.new`). `EffectRow` is the requirement a dispatch
  states — keys to the family each must be served as — with `insert`/
  `insert_if_absent`/`remove`/`get`/`contains_key?`/`keys`/`iter`/`len`/`empty?`,
  `subset_of?` (the first gap in key order, as a value) and `diff` (this row's
  entries first, then the other's extras, both in key order). Two details are
  load-bearing: **a family's label is not its wire spelling** — a tool reads
  `tool_call` in a message and `tool` in JSON, and the row's transparent
  serialization, the gap and the diff messages all read one or the other — and
  **the row is ordered**: Crystal's `Hash` iterates in insertion order where
  upstream's `BTreeMap` does not, so the sorted view is what `keys`, `iter`,
  serialization and diff order all read. `FamilyDescriptor` carries all seven
  variants' metadata and `#family` reads the kind back; its serde (and
  `HandlerDescriptor`'s) stays with the bus protocol, and both rows are `partial`
  for it. Coverage: `spec/crig/effect/row_spec.cr` — upstream's
  `a_row_is_checked_against_a_handler_table_and_names_its_first_gap` and
  `a_row_diff_names_every_difference`, plus the row's serialization and its
  one-entry-per-key rule, red first. Two named divergences: `subset_of?` for
  ameba's `Naming/PredicateName`, and the gap returned as a value rather than a
  `Result`. Next buildable piece: `ToolResult`'s wire form (its `ToolOutput` half has
  landed), then `Outcome`, which needs one decision (how a normalized
  `CompletionResponse(T)` crosses the bus) and `CompletionResponse`'s wire form.

- Phase 13 — **the last nine ledger rows, and the `in_progress` bucket reaches
  zero** (375 → 0 across the phase). The tail: the file loader's two cells
  (glob-read and in-memory bytes, already covered), the Hugging Face whisper and
  Perplexity sonar identifiers (which had no cell pinning their strings, so three
  and two respectively were added), `reasoning_constructors_and_accessors_work`
  (the port's cell covered three of upstream's six constructors; it now drives
  all six — plain text without a signature, `multi`, `redacted` with no first
  text, `encrypted` with no display text, and summaries with no encrypted
  content), and `reasoning_done_item_without_encrypted_emits_summary_only` (the
  port only tested an *empty* encrypted field; the new cell covers an item with
  **no** `encrypted_content` key at all and pins the one summary part under the
  item's id). The bucket now has its own guard: `spec/crig/ledger_triage_spec.cr`
  holds it at a hard zero beside the marker ratchet, so a row either names the
  cell that covers it or the gap it stands for. The ledger reads: 3,296
  `ported`, 179 `missing` (all registered in Phases 1, 3, 8, 9 and 12), 83
  `partial` and 165 `intentional_divergence`. Next: Phase 12's effect bus, the
  largest registered block.

- Phase 13 — **the request's document cells** (4 rows), and **one cell was only
  a substring check**. The two `Display` cells already pinned the whole
  rendering (id wrapper, sorted metadata line, trailing newline), and the
  "no documents" cell was there; but `test_normalize_documents_with_documents`
  was covered by a cell that asserted only the *count* of document parts and
  that one of them contained the text. Upstream pins the exact provider string —
  `<file id: doc-1>\nfirst\n</file>\n` — because that is what a provider receives,
  wrapper and newlines included, so a missing wrapper or a stray newline would
  change every request carrying a document and pass the port's cell. It asserts
  both documents' whole strings now. The bucket falls 13 → 9. Next: the file
  loader (2 rows).

- Phase 13 — **the epub loader** (4 rows), and **one cell was missing**. Three of
  upstream's cells were already covered (by-chapter with errors preserved, a
  single read, a read with its path); the fourth — `test_epub_loader_with_ignoring_errors`
  — chains `ignore_errors` at *both* levels, on the load and again on the chapter
  iterator, which is the only cell that proves a second filtering pass keeps the
  three chapters. Nothing else in the group showed a gap. Coverage: the new cell
  "ignores errors at both the file and chapter levels" in
  `spec/crig/loaders_spec.cr`. The bucket falls 17 → 13. Next: the request's
  document cells (4 rows).

- Phase 13 — **the two OpenAI `tests` groups** (10 rows), and **no gap**: the
  five strict-schema cells (`additionalProperties: false` on every object, all
  properties marked required, a `$ref` node stripped to `$ref` alone while its
  `$def` is still sanitized, `oneOf` rewritten to `anyOf`, and the recursion into
  nested objects) were already ported cell for cell in
  `spec/crig/providers/openai/openai_spec.cr`, and so were the five chat-request
  cells (the builder's model override winning over the client's model,
  `max_tokens` forwarded and omitted, the client's model when the request names
  none, and a request whose messages all filter out failing as a request error
  instead of being sent empty). Both groups were verified against upstream's
  bodies rather than re-derived from the row notes. The bucket falls 27 → 17.
  Next: the epub loader (4 rows).

- Phase 13 — **Gemini's `streaming/tests`** (6 rows), and **one gap behind
  them**: **a counter the metadata never carried was reported as zero**. Upstream
  maps every Gemini usage the one way (`From<&UsageMetadata>`): input is the
  prompt plus the hosted-tool prompt, output the candidates plus the thoughts,
  the total is their sum, and `cached_input_tokens`/`reasoning_tokens`/
  `tool_use_prompt_tokens` are **`Option`** — absent stays unknown. The port
  filled the three with `0` in *both* places it states the mapping
  (`UsageMetadata#token_usage` and the streamed chunk's `PartialUsage`), so a
  thinking-free reply claimed `reasoning_tokens: 0` rather than reporting
  nothing, and a recorded streaming cell had pinned that. Both now leave what
  Gemini did not send unknown, and `PartialUsage#token_usage` delegates to
  `UsageMetadata#token_usage`, so the two shapes cannot drift. Two cells were
  corrected rather than added to: the recorded streaming usage cell (its
  reasoning is now `nil`) and the five stream-decode fixtures, which spelled the
  finish reason `"Stop"` where Gemini sends `"STOP"` — the single-text-part cell
  now asserts the reason, as upstream's does, which is what exposed the fixture.
  Coverage: `spec/crig/providers/gemini/usage_metadata_spec.cr` (a new cell,
  red first) plus the corrected fixtures. The bucket falls 33 → 27. Next: the
  two OpenAI `tests` groups (10 rows).

- Phase 13 — **Cohere's `/v1/embed` reply** (8 rows), and **two gaps**. **A reply
  that did not carry `warnings` could not be decoded**: upstream's
  `Meta#warnings` is `#[serde(default)]`, but the port's field had only an
  `initialize` parameter default, and Crystal's `JSON::Serializable` reads a
  field's default off the *declaration* — so the default never applied and a
  documented reply (`meta` with `api_version` and `billed_units` alone) raised
  `Missing JSON attribute: warnings`. It is declared with the default now.
  **`BilledUnits` could not describe an image embed**: upstream keeps the token
  counters optional (an image embed bills `images`, never tokens), defaults
  `search_units`/`classifications`/`images`, maps a usage whose total is the sum
  of whichever counters were billed, and renders a `Display` naming images only
  when billed. The port had non-optional counters that read `0` when absent,
  no `images` at all, and neither helper — so an image embed's billing was
  dropped and an unbilled counter was reported as zero. All four landed, with
  the text and image embedding wires now sharing that one type (the wire's
  private `EmbeddingBilledUnits` duplicate is retired), which is how upstream
  spells it. Coverage: `spec/crig/providers/cohere/embedding_reply_spec.cr`
  (6 cells; the units and the warnings cells red first). The bucket falls
  41 → 33. Next: Gemini's `streaming/tests` (6 rows).

- Phase 13 — **`json_utils/tests`** (8 rows), and **the only gap was evidence**:
  `merge` and `merge_inplace` had no cells at all, so nothing pinned the rule
  the whole request builder leans on — merging combines two JSON objects key by
  key, the second wins a shared key, `merge` returns a new value while
  `merge_inplace` mutates its receiver, and a non-object operand is left alone.
  Both cells are new (`spec/crig/json_utils_spec.cr`), with the receiver-untouched
  and overwrite checks upstream's own cells imply. The other six rows map to
  cells that already existed under combined names: the three
  `parse_tool_arguments` shapes (empty, whitespace-only, whole JSON — an empty
  or whitespace argument string is `{}` so a streamed call with no arguments
  settles rather than failing) and the three `deserialize_maybe_stringified`
  shapes (a JSON-encoded string, a value that already arrived as an object, an
  empty string as `{}`). The bucket falls 49 → 41. Next: Cohere's
  `embeddings`/`mod.rs` (8 rows).

- Phase 13 — **the DeepSeek family** (8 rows), and **two gaps**. **The reply's
  identity was dropped**: upstream's `providers/deepseek.rs::CompletionResponse`
  keeps `id`, `model`, `object` and `system_fingerprint` beside its choices and
  usage, and its own doc says decoding retains "the remaining content and
  metadata"; the port's type had only `choices` and `usage`, so the legacy
  normalized reply reported neither a `response_id` nor a model. **A cut-off turn
  could not be decoded at all**: upstream deserializes `choices` through
  `deserialize_choices_dropping_incomplete_tool_calls`, which — under an
  output-length finish — drops a tool call whose arguments never closed, because
  the budget cut it off, rather than failing the whole reply. The port parsed
  every call's arguments eagerly, so a truncated DeepSeek turn raised a JSON
  parse error and its content and usage were lost. Both are fixed: the metadata
  is read and reported, and `Choice` passes the truncated terminal down so the
  call is dropped (a *finished* reply with unparseable arguments still fails, as
  upstream's `Length`-only rule states). The rule matches what the port already
  applies inline for OpenAI Chat and OpenRouter. The rest maps: `Usage` with its
  five counters and two detail blocks (all defaulted), `Choice`, `Function`'s
  stringified arguments and `ToolType`. Coverage:
  `spec/crig/providers/deepseek/completion_response_spec.cr` (4 cells; the
  metadata cell and the truncation cell red first). The bucket falls 57 → 49.
  Next: `json_utils/tests` (8 rows).

- Phase 13 — **`ollama/tests`** (8 rows), and **one cell was weaker than
  upstream's**. The group is otherwise wholly covered — the thinking cells
  (present, empty, streamed, beside tool calls), the message conversion, the
  `think`/`keep_alive` split and the `format` schema cells all existed and match
  upstream's bodies — but `test_tool_definition_conversion`'s port cell asserted
  only the `type` field, the name and one parameter's type, where upstream also
  pins the **description** and the whole parameter schema (a two-property object
  with an enum and both required keys). The source preserves all of it, so a
  conversion that dropped the description or narrowed the schema would have
  passed: the cell now asserts the description, the `format` property's enum and
  the required list, as upstream does. No new cells, so the suite stays at 3,740
  examples. The bucket falls 65 → 57. Next: `deepseek` (8 rows).

- Phase 13 — **the VoyageAI family** (11 rows), and one gap in it:
  **`Usage` required a counter Voyage does not send**. Upstream's
  `providers/voyageai.rs::Usage` is `{ total_tokens }` — every token of an
  embedding is input, so there is no prompt/output split — while the port
  declared `prompt_tokens : Int32` as a required field. A documented
  `/v1/embeddings` reply (`"usage":{"total_tokens":8}`) therefore failed to
  decode, and the legacy `embed_texts` path raised a `JSON::SerializableError`
  on every real response. `Usage` carries `total_tokens` alone now, and the cell
  driving the route's documented reply was red first. `VoyageExt` and
  `VoyageBuilder` — empty structs left from the pre-v0.43 shape, referenced
  nowhere — are retired in the same pass. The rest maps: the seven embedding
  identifiers and `model_dimensions_from_identifier` (1536 for `voyage-code-2`,
  1024 for the other six, `nil` for an unknown model), `EmbeddingData`,
  `EmbeddingResponse`, and the rerank reply types (already covered by
  `spec/crig/providers/voyageai/wire/`). Coverage:
  `spec/crig/providers/voyageai/embedding_response_spec.cr` (4 cells; two red
  first). The bucket falls 76 → 65. Next: `ollama/tests` (8 rows).

- Phase 13 — **`model/listing/tests`** (13 rows), and one live gap behind them:
  **the response-body preview was not lossy**. Upstream previews a failed
  listing's body through `String::from_utf8_lossy`, so a body that is not valid
  UTF-8 (a gzip page, a mis-encoded reply) still yields a valid string with each
  bad sequence replaced. The port built the preview with `String.new(bytes)`,
  which keeps the invalid bytes: the listing error's own message was then an
  invalid string — the shape that fails when it is serialized into an
  `ErrorReport` or written into a telemetry record, which is exactly where a
  listing failure ends up. `format_response_body_preview` scrubs now, and the
  cell driving it was red first. The rest of the group maps, with two cells
  strengthened while verifying them: the `ModelInfo` round-trip now carries
  upstream's `max_output_tokens` (a dropped field could not be noticed before)
  and the truncation cell pins the exact `\n...<truncated 3 bytes>` suffix
  instead of merely containing it. Coverage: `spec/crig/model_spec.cr` (16
  cells). The bucket falls 89 → 76. Next: `voyageai` (11 rows).

- Phase 13 — **Cohere's completion family** (21 rows), where the pass found
  **five** gaps, four of them visible to a caller. **The usage mapping invented
  counts**: a reply reporting only `output_tokens` was normalized to
  `input_tokens: 0` plus a total, where upstream leaves an omitted counter
  unknown and needs both halves for a total — and the billed-units `token_usage`
  the port carried (which reports exactly the numbers upstream does not) is
  retired. **A `system` message in the chat history was dropped**:
  `from_core_message` returned an empty list for it and the request only
  re-inserted the legacy `preamble` field, so a system message a caller put in its
  own history never reached Cohere; its decode direction rebuilt it as a *user*
  message. **A document's `data` was not key-sorted**, so the same document built
  in another order encoded to different bytes and moved the prompt-cache prefix.
  **`WireIds` was never applied**: a rig-issued tool id went out verbatim — a
  fresh random id per build — where upstream spells it a request-local alias
  `tool-<n>` shared by the call and its result, so one conversation encoded to a
  different body every time; a provider-issued call could also lose its provider
  id. In the stream decoder, **three narrower ones**: a call whose assembled
  arguments never parse failed the whole reply where upstream drops it
  (`IfMalformed::Drop`) and finishes; a `tool-call-start` that did not state its
  id, function, name and arguments opened a call upstream ignores; and an empty
  unary reply id became `""` where upstream filters it out. Coverage:
  `spec/crig/providers/cohere/usage_mapping_spec.cr` (6 cells),
  `.../request_conversion_spec.cr` (5) and three cells in `.../wire/chat_spec.cr`,
  12 red first. The six `streaming/tests.rs` rows were already covered by
  `main_spec.cr`'s `StreamingEvent` cells; they pointed at a `spec/crig_spec.cr`
  the monolith split removed. The bucket falls 110 → 89. Next:
  `model/listing/tests` (13 rows).

- Phase 13 — **Anthropic's completion family** (42 rows), where the **document
  conversion was wrong in four places**. Upstream's rule: a file id is a `file`
  source; otherwise the media type decides — a **PDF may be sent inline *or by
  URL*** (the URL source is PDF-specific and carries no media-type field, so a
  url-backed document with no media type *is* a PDF), a plain-text document may
  only be inline string or base64 data, and a document with **neither** a media
  type nor a URL fails for want of one. The port refused every url-backed document
  ("Only base64 encoded data is supported for PDF documents"), so a **url-backed
  PDF — a capability upstream has — could not be sent at all**; it read a
  url-backed document with no media type as that same failure rather than as a
  PDF; it silently fell back to base64-PDF for a non-URL document with no media
  type instead of upstream's `Document media type is required`; and a plain-text
  URL named the PDF message. The branch mirrors upstream now, with
  `spec/crig/providers/anthropic/document_conversion_spec.cr` (7 cells, four red
  first). The rest maps: the version constants, the six enums, the four request
  types, the three streaming types and the thinking/redacted-thinking cells. The
  bucket falls 152 → 110. Next: `cohere/completion` (21 rows).

- Phase 13 — **Gemini's Interactions family** (87 rows), and **two live gaps** in
  the status vocabulary. The legacy request builder is whole — 65 source rows
  (`CreateInteractionRequest`, `GenerationConfig` with its `empty?`,
  `InteractionStatus`, `InteractionUsage`, the content/tool/result types, the three
  exchange helpers with `queries`/`urls`/`code_snippets`/`result_items`/`outputs`,
  the citation and annotation types, the streaming event vocabulary) — and its 15
  cells were already in `spec/crig/providers/gemini/main_spec.cr` under other
  names. What the pass found is `InteractionStatus`: the enum was missing
  `incomplete`, `budget_exceeded` and an unrecognized value (upstream preserves a
  status it does not name verbatim rather than refusing the reply), and
  `is_terminal` listed three terminal kinds where upstream's rule is **"anything
  but `in_progress`"** — so `requires_action`, which needs caller-supplied tool
  results rather than more polling, read as still running, and an unrecognized
  status would have spun a poll loop instead of stopping it. Both are fixed (the
  port reads every status and keeps an unknown one's own spelling on the way out),
  with a cell driving every status and the terminal rule, red first. The bucket
  falls 239 → 152. Next: `anthropic/completion` (28 + 11 streaming cells).

- Phase 13 — **Gemini's legacy completion surface, verified whole** (49 rows from
  the `in_progress` bucket). The 27 symbols of `providers/gemini/completion.rs`
  (the eight preview model ids, `Role`, `FinishReason`, `flatten_schema`,
  `AdditionalParameters` with its helpers, and the request/reply types), the 4 of
  `embedding.rs` and the 18 upstream completion cells all map onto
  `src/crig/providers/gemini/completion.cr`, `embedding.cr` and
  `spec/crig/providers/gemini/main_spec.cr`. The schema machinery matches upstream
  exactly: `flatten_schema` resolves a `$ref` by replacing the object (siblings
  dropped, as upstream drops them), accepts only `#/$defs/…` and
  `#/definitions/…`, and makes a non-object `$defs`, an unsupported form and a
  missing reference request failures. The bucket falls 288 → 239. Next: the
  family's `interactions_api/` rows (87 — the legacy request builder the port
  has, plus the wire Phase 9 owns).

- Phase 13 — **the last four groups, and the triage drain closes at 0.**
  `observe`'s three rows and the observation comparison are registered in Phase 12
  with the observation log (a fact states which effect it is about; a trace's
  completeness is counted against the sink's dropped facts, so both need the
  effect bus's ids). `test_utils`'s 28 rows are **unported by design** and are now
  recorded against the stand-in that replaces each one — `spec/support`'s
  `test_models.cr`, `wire_completion.cr`, `wire_embedding.cr`, `wire_stream.cr`,
  `wire_transport.cr`, `openai_chat_stream.cr` and the relay cells' local origin.
  The upstream test corpus's 14 are recorded in its adoption item:
  `pull_protocol`'s seven belong to the effect bus, `driver_adoption`'s three scan
  *upstream's* own source layout, `out_of_tree_decoder` exists for Rust's
  `Send + 'static` bound, and two of `websocket_off_runtime` are the
  scripted-session cells that landed in the previous commit. Ledger totals:
  **3,894 rows at the v0.42 baseline → 3,721 on the pinned tree, 1,293 markers →
  0.** Next: the 288-row `in_progress` bucket, one family at a time.

- Phase 13 — **the websocket script** (11 rows), and the **four bugs** compiling
  that path for the first time exposed. Upstream drives its Responses websocket
  session through `rig_http::ws_client::WebSocketConnection` (a crate outside the
  ledger's pinned scope), which is what lets its tests script a peer instead of
  running a server. The port's session was bound to `HTTP::WebSocket`, so its turn
  logic had **never been compiled** — only its parsers were tested. The seam
  landed as `WebSocketConnection` + an `HTTP::WebSocket` adapter +
  `ResponsesWebSocketSession.from_connection`, and the peer as
  `spec/support/websocket_script.cr`. Four bugs fell out: the turn was rebuilt
  with a `from_json` the type has no constructor for; `parse_server_event` and
  `terminal_response_result` were called as session methods when they are module
  functions; `wait_for_completed_response` passed a `ResponseChunk` where its
  helper takes the payload and never checked the chunk was terminal; and the
  session's peer channel had **capacity 0** — a rendezvous that deadlocks a
  synchronous peer inside the session's own `send`. Four cells now drive a real
  session without a socket. Ratchet 60 → 49. Next: `observe`, `model`, then
  `test_utils` (unported by design) to finish the drain.

- Phase 13 — **the small root files** (13 rows), and the gap among them:
  **`to_canonical_string`**. Upstream's `json_utils::to_canonical_string` is
  compact JSON with object keys in lexicographic order at every depth, and it
  exists so that identical content encodes to identical **bytes** however the
  objects were built. The port had no counterpart, and Crystal's `Hash` iterates
  in insertion order — so a request carrying the same parameters built in another
  order sent a different wire prefix, which is a permanent prompt-cache miss and
  an unreplayable recording. It landed with three cells (opposite insertion
  orders produce one string, keys sorted at every depth with array order
  retained, scalars and compactness untouched), red first. The rest maps: the
  media response constructors, `TranscriptionRequest::from_file` →
  `TranscriptionRequestBuilder#load_file`, the two `Normalize*Response` traits
  (Gemini-only upstream; the port states the normalization as its
  `generateContent` wires' decoders, as Phase 11 retired the media model traits),
  the sorted-map serde adapters (no map-typed field exists here; the sorting
  guarantee is `to_canonical_string`'s), and the two encode-failure cells
  (`EncodeError` collapses upstream's five constructors into two — no `From` in
  Crystal). Ratchet 73 → 60. Next: the websocket script helper.

- Phase 13 — **`operation`** (10 rows), and the one gap in them:
  `Embedded::over`. An embedding fold reads its provider and its **declared
  width** off the call it belongs to (upstream's `Embedded::over(documents,
  &call)`), so a reply is checked against the width the endpoint published rather
  than one a caller restates — the port had only the raw constructor, and both
  the embedding and image-embedding operations restated `call.wire.name` /
  `call.wire.capabilities` inline. `over` is that constructor now (red first:
  `spec/crig/operation/embedded_over_spec.cr`) and both sites use it. The rest
  maps: `Whole` (a whole-answer fold: no events, the end is the response),
  `Whole.stamping` → `Operation::Stamped` (stated over the `Stamp` trait rather
  than as upstream's `fn` pointer — a `Proc`-parameterised variant on a generic
  fold is the closure shape this compiler cannot take, as `Opened#with_frames`
  found), `Traced`, and the three reasoning-provenance cells. Ratchet 83 → 73.
  Next: the small root files, then the websocket script helper.

- Phase 13 — **`embeddings` and `vector_store`** (22 rows), the first group of the
  sweep to find **no behavioral gap**: the distance reductions (fixed 256-element
  chunks, left-to-right summation inside and across, cosine clamped before
  `acos`), the image helpers (magic-byte sniffing plus a URL-safe unpadded
  SHA-256 document id) and the in-memory store (best-embedding scoring, generated
  ids that never replace a stored document, a tie-keeping score cutoff) all
  already matched upstream — the rows were stale, and their cells had survived
  the monolith split under other names. The pass still strengthened one:
  `image_document`'s cell pinned only the *shape* of the identifier, and now pins
  the **whole string** for a PNG and for unknown bytes, computed independently of
  the port — two implementations that spell it differently would make the same
  image two documents, and two vector-store ids. Ratchet 96 → 83. Next: the
  `operation` group.

- Phase 13 — **`telemetry` and `id`** (17 rows), and two gaps the span cells
  turned up. **A modality span recorded system instructions it never declared**:
  `SpanBuilder#build` declared `gen_ai.system_instructions` only for a completion
  but recorded the value whenever a caller set it, so a rerank span carried a
  field nothing could read — upstream's `modality_spans_ignore_system_instructions`
  now fails-first-then-passes, and the recording is completion-gated. **A
  wire-driven embedding model could not back a vector store**: upstream's
  `Embeddings` wire *is* an `EmbeddingModel`, so `store.index(model)` accepts it;
  the port's `Driver::Model` had no `embed_text`, so only legacy client models
  could be indexed. It now answers the embedding-model conveniences from the
  operation (`embed_text`/`embed_texts`/`…_with_usage`, plus the wire's
  `max_documents`/`ndims`), which makes the upstream cell portable:
  `spec/crig/telemetry/embedding_seam_spec.cr` drives a direct embed and a
  `top_n` query and finds two usage records on the same span. Also
  `PROVIDER_REQUEST_ID_FIELD` became a constant rather than a literal, and a
  modality span under a near-miss parent got its cell (it neither warns nor
  adopts). `id` mapped whole. Ratchet 113 → 96. Next: `embeddings` and
  `vector_store`, together.

- Phase 13 — **`provider_response`** (25 rows), and the schema its stored form
  was missing. Every row mapped, but probing the wire found four divergences a
  replay record would feel. Upstream's `ProviderResponseErrorWire` is
  `#[serde(deny_unknown_fields)]` over an `http::StatusCode`; the port's generated
  codec accepted a record naming `headers` (another format's field) and a status
  no HTTP response can have (`99`). `with_headers(nil)` was a no-op where
  upstream clears, because the first-capture rule had been pushed *into* the type
  instead of the two error-level callers that own it. And the type had no
  structural equality, so the round-trip its own cell asserts could not even be
  stated. The codec is explicit now (six fields; `code`/`transient` only when
  set; `refusal` only when true; status checked against 100..999), `refusal` is a
  `bool` as upstream's field is, `with_headers` replaces, and `==`/`hash` compare
  every captured fact. Coverage: `spec/crig/provider_response_wire_spec.cr`
  (6 cells, red first) plus the three stamping cells the rows named. Ratchet
  128 → 113. Next: the rest of the mapping sweep, `telemetry` or `id` first.

- Phase 13 — **the `streaming` event vocabulary** (21 rows), and the divergence a
  stale group still hid. Every row was stale: `Transcript`, `Item`, `PartKind`,
  `SequenceError`, `StreamEvent` and the methods around them had landed with
  Phase 2's stream work, so the sweep was a probe rather than a port. The probe
  paid anyway. Upstream's serde derive makes **both** `Item` arms carry a `value`;
  the port read an *absent* one as a null payload, so a malformed recorded
  transcript came back as a modeled-but-empty item instead of
  `SequenceError::Shape`. `parse_item` now distinguishes a stated `null` (a
  payload) from an absent value (a malformed item), with a cell that pins both
  (`refuses an item that carries no value`) — red first. Ratchet 148 → 128.
  Next: the rest of the mapping sweep, `provider_response` first.

- Phase 13 — **the driver group** (45 rows), and the missing builder it turned
  up in the reply vocabulary. Upstream's `Opened::map_frames` — "the same reply,
  its frames passed through `frames`, what a transport that wraps another uses to
  watch or rewrite a reply in flight" — had no port, so both wrapping transports
  (`ObservingTransport` and the Gemini `Caching` transport) rebuilt the reply by
  hand, restating all six facts at each site: a fact added to `Opened` later
  would be silently dropped at both. `Opened#with_frames` now states the half
  that matters (the caller builds its lazy wrapper — an `Enumerable` needs no
  callback — and every fact rides along), both sites use it, and
  `spec/crig/wire/opened_spec.cr` pins the vocabulary. **The closure shape does
  not translate**: a block-typed or `Proc`-typed parameter on the generic
  `Opened(Frame)` makes Crystal's semantic analysis hang (a 20-line repro never
  finished; the project analyzes in 7 s), so upstream's signature has no direct
  analogue. The rest maps: `Model`/`name`/`id`/`capabilities`/`call`/`stream`,
  `Exchange`, all of `Opened`'s `with_*` builders, `Opening`'s
  `new`/`ready`/`failed`, and `driver/tests.rs`'s three cells onto the specs that
  already held them. Registered in Phase 12: `local.rs` (6 rows — a generic
  `Local<Op>` cannot exist, because the driver looks a wire's parts up as
  constants and `alias Op = <type parameter>` does not compile), `dyn_model`
  (15 rows, the erased model) and the per-attempt observation context. Ratchet
  244 → 148, which also corrects the previous commit's missed drop. Next: the
  rest of the mapping sweep, the `streaming` event vocabulary first.

- Phase 13 — **the `src/client/*` sweep**, and the one real gap in it: the env
  reader. Upstream's `client/env.rs` refuses a variable that is *present but not
  valid Unicode* — "silently ignoring it would send a request with the wrong
  configuration" — and Crystal can express that arm because its environment is a
  byte string, so an invalid byte survives the read and would reach a request
  header as a credential the provider never meant.
  `Crig::Client.required_env_var`/`optional_env_var` now check
  `valid_encoding?` and report the same `EnvironmentVariable` failure as an
  absent variable; the two cells were red first. The rest maps or registers:
  `macros.rs`'s four rows onto the port's wire-on-a-transport shape
  (`Driver::Model(wire, transport)`, the wire holding the configuration —
  Crystal needs no `http_client!` macro, and `connect`/`with_http`/`config` are
  `Driver::Model.new(...)`, a rebuilt model around the same wire, and `#wire`);
  the seven provider client files onto their configurations' constructors,
  `from_env` and capability builders; `verify/tests.rs`'s two cells onto
  `spec/crig/driver/verify_spec.cr`, which already held them. Eight new cells
  landed as `spec/crig/client/config_json_spec.cr`: the six configurations whose
  stored JSON matches upstream byte for byte **and reads back** (the credential
  redaction sentinel must decode as an empty credential), Copilot's stored form
  as a documented `partial` — upstream's `CopilotConfig` is a two-field
  projection of the OpenAI configuration, while the port stores `OpenAIConfig`
  on the `COPILOT` dialect, which is what lets a reloaded configuration rebuild
  its wire — and "a client keeps the configuration it was built from" across a
  transport swap. Registered instead: Gemini's five client capability rows
  (Phase 9), the two caching rows (Phase 8), and the env-reader adoption
  (Phase 3), because the configurations still read `ENV` directly. Next: the
  mapping sweep.

- Phase 13 — **OpenRouter's orphaned evidence**, and the second stored form it
  hid. The 77 rows were all `in_progress` with the same note ("no Crystal
  reference survived the re-base"), and the coverage they had was a single
  lumped cell inside a 1071-line monolith — which is why one behavior had no
  port at all: upstream's `ProviderPreferences` has **two** serializations. The
  `Serialize` derive is the bare preferences object; `to_json()` is that object
  under a `provider` key, the shape `additional_params` takes. The port only
  produced the wrapped one, so `test_provider_preferences_serialization_skips_none`
  — which reads the bare object — was unrepresented. `#to_provider_json` is the
  bare form now and `#to_json_value` wraps it. The pass also retired the three
  convenience methods upstream does not have (`fastest`, `lowest_latency`,
  `zero_data_retention`); `cheapest` stays, since it is upstream's. The split:
  `spec/crig/providers/openrouter/provider_preferences_spec.cr` (36 cells, one
  per upstream test named after it, plus a `cheapest` cell upstream does not
  ship), `.../completion_response_spec.cr` (the reply's 6 cells, moved verbatim)
  and `.../message_decode_spec.cr` (an assistant reply that omits
  `reasoning_details`). `openrouter_main_spec.cr` goes from 1071 to 701 lines.
  The 244-row triage ratchet does not move (these rows never carried markers);
  the repo-wide `in_progress` bucket falls 375 → 298. Next: the `src/client/*`
  sweep.

- Phase 13 — the provider stragglers, and the one gap left in them: the port had
  **no trace logging at all**. Upstream `providers/internal/mod.rs` states two
  logging targets (`Completions`, `Streaming`) and `trace_json`, which dumps an
  encoded request as pretty JSON at TRACE; every wire upstream calls it from did
  nothing here. Both landed as `src/crig/providers/internal/log_target.cr`, and
  the six ported wires call it — the OpenAI Chat, OpenAI Responses and Responses
  websocket requests, Anthropic, Cohere and Ollama — under their own stdlib
  sources (`rig.completions`, `rig.streaming`; upstream's `tracing` literals are
  `rig::completions`/`rig::streaming`, and a `Log` source is a dotted hierarchy,
  so that is how a host enables one). It is free when the target is off: the body
  is formatted inside the log block, which Crystal does not call unless the
  source admits `Trace`, and a wire that keeps its body as JSON text (Ollama)
  passes the text so an off target never re-parses it. Coverage:
  `spec/crig/providers/internal/trace_json_spec.cr` (6 cells, red first — the
  labelled pretty dump, nothing while the target is off, one source per target,
  the unparsed text body, and two cells driving the Cohere and Ollama wires so the
  wiring is proven, not just the helper). The rest maps: OpenRouter's
  `Usage`/`PromptTokensDetails` (beside the client, where v0.43 moved them
  upstream) and its four truncation and model-role cells, llama.cpp's
  `Timings`/`CompletionResponse` and its three cells, Mistral's
  `Usage`/`PromptTokensDetails` and its truncation cell, `Thoughts.new`, and the
  three dialect constants (`Dialects::CHATGPT`, `Dialects::XAI`,
  `MOONSHOT_CHINA_ANTHROPIC_BASE_URL`). One sibling row was re-pointed while it
  was in hand: OpenRouter's `CompletionTokensDetails` named a **directory**
  (`src/crig/providers`) as its evidence. The triage ratchet moves to 244. Next:
  OpenRouter's 38 `in_progress` rows, whose evidence the re-base dropped.

- Phase 13 — the Ollama family, and the last real gap the sweep found. Two of
  the daemon's wires were missing outright and landed: `Wire::Embeddings`
  (`POST /api/embed`, reporting the width from the caller or the model's
  published dimensions — metadata the daemon is never sent — and decoding its
  vectors for the fold to pair with the texts that were sent, its single counter
  read as input) and `Wire::Models` (`GET /api/tags` as one unpaged page), with
  `OllamaConfig#embedding` and `#models`. The pass then found a **live bug in the
  tool exchange**: a replayed tool result travelled under the *call id* as its
  `tool_name`, and neither a daemon-issued `tool_call_id` nor the daemon's id on
  the assistant's tool call was carried at all. Ollama correlates a result by the
  tool's name, and by a call id only when the daemon issued one, so the port now
  states both: `ToolCall.from_core` keeps the provider handle, the wire `Message`
  carries `call_id` (wire `tool_call_id`), and a handle rig minted travels as
  neither. Coverage: `spec/crig/providers/ollama/wire/non_chat_wires_spec.cr` (7
  cells) and `.../chat_tool_identity_spec.cr` (2 cells, the upstream
  `daemon_issued_call_ids_replay_and_minted_handles_do_not` cell), both red
  first. The rest of the family maps: nineteen model tags spelled as the daemon
  publishes them, the listing reply types, the configuration's constructors and
  stored form. The triage ratchet moves to 265. Next: the remaining stragglers.

- Phase 13 — the VoyageAI family, verified whole. All 17 rows map: both wires
  (`Embeddings` with `input_type`/`truncation`/`output_dimension` — where `false`
  is a value and only an unset option is absent — and `Rerank` with `top_k`/
  `return_documents`/`truncation`), the `RerankReply` union with its 200-error-
  envelope arm, `EmbeddingsDecoder` pairing the reply's vectors with the texts
  the request carried, and a `VoyageAiConfig` that matches upstream member for
  member. Both upstream cells were already ported, including the one that
  matters for index sizing: the width an embedding wire reports is the width it
  asked for. One row is `partial` because upstream's `RerankErrorEnvelope` is
  only a marker set for the classifier — the port states the markers inline and
  keeps the body verbatim. The triage ratchet moves to 297. Next: `ollama`, the
  biggest provider surface left.

- Phase 13 — the shared wire model, verified whole. All 45 rows of `wire.rs` and
  `wire/secret.rs` map, so this is the second family to close with **no gap**:
  `Body` (bytes or multipart, rendering its shape and size but never its bytes),
  `Encoded` with every setter a wire states (`request_id_header`,
  `relaxed_content_type`, `route`, `projection`, `analysis_only`), `Descriptor`
  with its capabilities and telemetry mapping, `Capabilities`, `Flow`/`Mode`,
  `Out`, `Reply`, `Shared`, `Decoder`, `Fold`, `Operation`, `Wire`, `Json`,
  `Call#instrument`, the `WireEvent` factories, and `Secret` with its whole
  contract (redacted rendering, sentinel-to-empty deserialization, `expose`,
  `empty?`) — already pinned by `spec/crig/wire/encoded_spec.cr` and
  `spec/crig/wire/secret_spec.cr`. Four rows are documented `partial`s for one
  reason worth naming: `Free`, `Assembled`, `Ended` and the sealed
  `Closing`/`Emit` traits are Rust **type-system devices** — markers and
  zero-sized proofs that make a fold's contract unforgeable at compile time.
  Crystal's folds are structural, so nothing is modeled and nothing observable
  changes. The triage ratchet moves to 314. Next: the small provider families,
  the last groups that can still hide a real gap.

- Phase 13 — the observation vocabulary, and the adapter half behind it. The
  group splits three ways and each part landed as what it is. The **adapter
  half** maps onto the port's value model (`AdapterEvent`, `AdapterUsage`,
  `AdapterVerdict`, `AdapterErrorBoundary`, `ObservedError`, `ObservationSink`,
  the scrubbing helpers), and its three cells hold: two failures at different
  boundaries stay distinct, a credential split by a control character cannot be
  reconstituted, and a URL's userinfo and credential query parameters are
  scrubbed out of a message or an allowlisted header echo. The **vocabulary**
  landed as data a trace carries: `Stage` (the seven places a fact can be seen,
  snake-case both ways), `Emitter` (name and optional version, with `unknown`
  reserved rather than inferred) and `Reason` (a code a comparison keys on and
  a detail a reader reads, with `from_report` taking a report's kind and
  message). Coverage: `spec/crig/observe/vocabulary_spec.cr` (5 cells, red
  first). The **observation log** — `Observation`/`Action`/`Subject`/
  `OutcomeSummary`, the capture-and-ring `ObservationLog`, `ObservationTrace`,
  the `Clock`/`Witness`/`HostAction` traits and the live attempt context — is
  registered in Phase 12, because an observation states which effect it is
  about and that needs the bus's ids. The triage ratchet moves to 359. Next:
  `wire`.

- Phase 13 — the serve group, and the one piece of it that is data. The erased
  handler is Phase 12's runtime, but `ServingPolicy` is not: it is the driver's
  command and event capacities and its per-handler ordering flag, retained so a
  recording and its replay agree about how many commands and events a run held.
  It landed as `src/crig/serve/serving_policy.cr` with upstream's defaults (16
  commands, 64 events, concurrent serving) and its stored form, covered by
  `spec/crig/serve/serving_policy_spec.cr` (2 cells, red first). The other 75
  rows are registered in Phase 12 with the reason each waits: the reply/stream
  union, the dispatch identity, the resolver and tap, the four adapters, the
  recorder, the writer, and the layer vocabulary — whose payloads
  (`Decision::Patch(EffectKind)`, `Verdict::Replace(Outcome)`) need the effect
  half that list already holds, so it lands after that, not before. The triage
  ratchet moves to 438. Next: `observe`.

- Phase 13 — the effect key grammar, and the half of `effect/` that is
  vocabulary. The group was expected to register whole, but a handler key is
  data, not dispatch: `src/crig/effect/` now holds `HandlerKey` (a transparent
  string) and `KeyParts` (its grammar, `owner/kind:label#generation`) plus the
  six family key constructors. The grammar's defining property is that every key
  reads back into its parts and writes out unchanged — the owner takes the first
  `/` only when both sides are non-empty, the generation takes canonical decimal
  digits after the last `#` (a lone `0` counts; `00`, `+1`, `-1` and an
  overflowing decimal stay label text), and the kind takes the first `:` the same
  way — so a recorded or stored key is safe to replay. Coverage:
  `spec/crig/effect/key_grammar_spec.cr` (4 cells, red first). The other 54 rows
  are the bus the keys select into: dispatch, the served-effect traits, the
  family DTOs, the descriptors and the row algebra, all registered in Phase 12
  with the row algebra named as the next buildable piece. The triage ratchet
  moves to 514. Next: `serve`.

- Phase 13 — the error taxonomy, verified whole. All 53 rows (`error.rs` and its
  tests) map onto landed counterparts, so this slice is the first to close with
  **no gap at all**: `ErrorKind#code` (and `from_code`, which refuses an unknown
  code rather than filing it as `Other`), every `ProviderError` constructor with
  its `kind`/`retryable?`/`report`, the nine `with_*` setters spread over the
  error and the report, `ErrorReport.new` and its `provider_response_body`
  through the shared helper module, `EncodeError.request`, `MemoryError#report`
  and `ToolExecutionError#report`, plus the report's stored form, the retry
  table, the decode boundary, and the vector-store and memory wrappings that
  keep their nested sources. Two cells make the tool half explicit
  (`spec/crig/tool/retryability_spec.cr`): the override-then-default verdict
  with a refusal's disposition, and one answer through the stored value, the
  predicate and the report for every kind. The two Rust type aliases
  (`BoxError`, `SharedError`) stay `partial` — Crystal has no boxed error, so a
  cause travels as an `Exception?` field. The triage ratchet moves to 587. Next:
  the `effect`/`serve` registrations, which will not map.

- Phase 13 — the provider registry, and the feature behind the registration.
  `providers/registry.rs` (57 rows) looked like another pass of "unported by
  design", but its credential-free half is a real host-facing catalog and was
  buildable now, so it landed instead of being registered: `Format`,
  `SelectionError`, `ProviderId`, `ProviderConfig`, `Provider`, `RefError` and
  `ProviderRef` in `src/crig/providers/registry/`, over the three dialect tables
  (`OpenAI::Wire::Dialects`, `Anthropic::Wire::Dialects`, Gemini's own name,
  plus a new `Gemini::API_KEY_ENV`). A reference reads
  `vendor[/format]:model`, canonicalizes a bare vendor to its qualified spelling
  (`deepseek:chat` → `deepseek/openai:chat`), keeps the model identifier's own
  `:` and `/`, and never carries a credential: it stores as that string when it
  names a registered selection, or as `{config, model}` when it carries an
  explicit configuration whose host and options must survive. Resolution refuses
  an ambiguous bare vendor with the qualified alternatives it accepts, an
  unknown family name, an unregistered pair, and a malformed selection, each by
  kind. Coverage: `spec/crig/providers/registry_spec.cr` (19 cells, red first).
  The half that cannot be built yet is the live one — turning a reference into a
  running model needs the erased-model construct and the serve handler — so
  `completion_model`/`completion_model_with`/`completion_handler` and the five
  endpoint cells are registered in Phase 12's deferred list with their
  stand-ins. The triage ratchet moves to 640. Next: the rest of the
  registration passes.

- Phase 13 — OpenAI's `wire*` family, and the route-dispatching wire it is
  missing. 61 of the 88 rows are mappings and now name their homes: the
  `OpenAIConfig` surface (its constructors, the env readers, every `with_*`
  setter, the route and instruction placement), the dialect table's regional
  rows and its `all`/`by_name` registry, the chat wire's three opt-ins and its
  five cells, the terminal-record DTO and its usage normalization (with the
  dialect's unreliable-reasoning quirk), the non-chat wires and the rerank
  shape. Two cells are new: the rerank wire's Jina body and its batching ceiling
  (`wire/rerank_wire_spec.cr`), and the Responses strict-tools default as the
  dialect's own capability rather than the chat route's. The other 26 rows are a
  **genuine gap, registered in Phase 9**: upstream has one wire over the
  chat/Responses choice — `wire::route::OpenAiWire` with `OpenAiEvent`/
  `OpenAiDecoder` — that picks its route from the configuration, the dialect's
  `model_route` hook and the model name, and whose option setters no-op on the
  route they do not belong to; the port returns the union
  `ChatWire | Responses` and each wire carries its own options, so every
  per-route behavior is reachable but no object states which options apply
  where. The hooks (`DialectHooks`, `CompletionEnvelope`, `ModalityEnvelope`)
  are registered with it: the port keeps Copilot's envelope in its client and
  its route rule in `codex_model?`. Why the port cannot simply wrap: its writer
  is typed by the event (`Wire::Out(Op, E, …)`), so a union decoder needs an
  adapter that narrows to each sub-decoder's writer. The triage ratchet moves to
  697. Next: the registration passes, which are the largest drain left.

- Phase 13 — OpenAI's Responses family, and the four gaps it hid. Most of the 52
  rows mapped onto the existing Responses specs (phase replay and slots,
  metadata, terminal statuses, strict tools, websockets, compaction). Four
  behaviors were not: **request-local tool ids** were never planned on this
  wire, so a rig-issued call went out under a random core id while the Chat wire
  spelled `tool-<n>` — `ResponsesRequestBuilder#build` now runs `WireIds` over
  the source history and `InputItem.assign_wire_tool_ids`/`#with_call_id` assign
  the spelling in source order; **the reply's message id** preferred the
  terminal body's first message item where upstream's recorded
  `output_item.done` id outranks it, so a gateway that renamed items mid-stream
  reported the wrong `msg_…`; **an unparseable function-call restatement became
  a tool call** (upstream closes it with `IfMalformed::Drop`); and a
  **websocket close frame** flattened to a fixed sentence instead of the peer's
  own reason. The pass also made the *unary* Responses fold parse a call's
  arguments where it had passed the wire string through — the fold-parity cell
  caught the streamed/unary disagreement. Coverage:
  `responses_api/streaming_classification_spec.cr` (4),
  `responses_api/streaming_restatement_spec.cr` (11),
  `responses_tool_ids_spec.cr` (2), a websocket close-reason cell and the
  explicitly strict wire tool beside a caller's non-strict one. Two cells stay
  on the wire because the legacy `ResponsesCompletionModel` fold attributes text
  by item id rather than by output slot; that divergence is registered in Phase
  9's deferred list with its stand-in and the specs to keep green. The triage
  ratchet moves to 785. Next: the OpenAI `wire*` family.

- Phase 13 — OpenAI's chat-completions family, and the three gaps it hid.
  Most rows mapped (the image tool-result gate, refusals, `service_tier`,
  `tool_choice`, the file-id document part, mixed user content, tool-call
  truncation, reasoning keys), and two coverage cells were missing — a mixed
  text-and-image result refused as a whole, and an image part round-tripping
  through its wire tag. Three behaviors were not ported. **Video parts** had no
  spelling on this wire: a `UserContent::Video` was refused as unsupported, so
  `Chat::UserContent` gained the `video_url` part both ways (a URL as it is,
  base64 bytes as a data URI in their own mime type, the sources a string
  cannot carry refused) and OpenRouter's own part maps it. **Request-local tool
  ids** were never planned: `WireIds` (landed for Gemini's Interactions route)
  now runs over the Chat request, so a rig-issued id replays as a deterministic
  `tool-<n>` no provider id of the request uses and each result answers its own
  call. **Structured reasoning replay** was decode-only — the
  `reasoning_details` quirk was read by the fold and never written, so a signed
  OpenRouter turn replayed as plain text. `Wire::Chat::ReasoningDetail` now
  carries id, format and index both ways and `from_content` builds the entries
  from core reasoning parts. Coverage: `chat_video_part_spec.cr` (4),
  `wire/chat_tool_ids_spec.cr` (the upstream transcript),
  `wire/chat_reasoning_detail_replay_spec.cr` (2), two gate cells and a
  refusal-join cell, and an `additional_params`-precedence cell on the wire. The
  OpenRouter rewrite cell was corrected with it: it had asserted the
  `reasoning_content`→`reasoning` rename on a turn the shared message no longer
  writes that key for. The triage ratchet moves to 837. Next: the OpenAI
  responses_api family.

- Phase 13 — Gemini's model-listing wires, and the family's triage closed.
  The listing route had no wire: `Wire::Models` (GenerateContent, credential as
  the query's last pair) and `Wire::InteractionsModels` (the same route, the
  credential in an `x-goog-api-key` header) now share `ModelsDecoder`, which
  folds a page into its models — `baseModelId` or the resource name without
  `models/`, the display fields and published limits — and drops an empty cursor
  instead of re-sending it; both store as their configuration alone. Coverage:
  `spec/crig/providers/gemini/wire/models_spec.cr` (6 cells, red first). The
  completion and cached-request cells map, and the remaining 24 Gemini rows are
  a documented gap registered in **Phase 9's deferred list**: the
  GenerateContent, embedding and Interactions wires (the port still drives
  completions and embeddings through the legacy client path, and Phase 8's
  `Model::caching` waits on GenerateContent too). The triage ratchet moves to
  862. Next: the OpenAI family.

- Phase 13 — Gemini's cached-content surface, verified whole. The builder
  (`NewCachedContent`) carries upstream's `new`/`content_block`/`tools`/
  `tool_config`/`display_name`/`expiry` with `CacheExpiry.ttl`/`expire_time` and
  Gemini's duration encoding, the wire (`Wire::CachedContents`) the
  create/list/get/update/delete methods and its stored form, and the listing
  page `entries`/`next_page_token`/`resource`. The seven exhaustive-validation
  cells map onto `cached_content_spec.cr` and the serialized-wire cell onto
  `wire/wire_storage_spec.cr`; the one cell without a counterpart — content
  blocks accumulating in order — is now ported. The triage ratchet moves to 928.
  Next: Gemini's remaining rows (the Interactions DTOs and the
  completion/embedding/model-listing cells).

- Phase 13 — Gemini's module and caching surfaces, and the text-signature gap
  they hid. Most rows mapped (`GeminiConfig` and its constructors/env/base-URL,
  the API-key variable, `GEMINI_API_BASE_URL`, `Caching::AutoCache`), but the
  extras constants and helpers were missing — and with them a Gemini **answer
  text's signature was lost both ways**: a reply's `thoughtSignature` on a
  non-thought text part was dropped when the turn folded into core content, and
  a replayed signed text was encoded without it, which the service can reject.
  The helpers now live in `src/crig/providers/gemini/text_signature.cr`
  (`GEMINI_TEXT_EXTRAS_KEY`/`GEMINI_RAW_CONTENT_KEY`,
  `text_signature_extras`, `text_thought_signature`, `text_signature_at`), the
  fold records the signature on the text's own `gemini` extras and the encoder
  reads it back onto the part. Coverage:
  `spec/crig/providers/gemini/text_signature_spec.cr` (4 cells, red first). The
  triage ratchet moves to 949. Next: the rest of the Gemini family (cached
  content, the Interactions DTOs, and the completion/embedding cells).

- Phase 13 — the Anthropic family, verified whole. Every `missing` row has a
  ported counterpart — the configuration and its env/dialect/base-URL/version/
  beta setters, the dialect table (`Dialect`, `Quirks`, `MaxTokens`, the
  registry and the five gateways), `ModelsPage`, `MessagesDecoder`, and the
  wire's caching/strict-tools opt-ins — and every upstream cell maps to an
  Anthropic cell. One coverage gap was closed: two `tool_use` blocks with an
  empty id in one stream must stay two calls (upstream's
  `an_empty_tool_use_id_is_minted_not_keyed_on_the_empty_string`); the behavior
  already held, so the cell is characterization. The same pass corrected the
  wire spec's header, which still claimed the port refused streamed requests
  after `plans/v43.md` had closed that divergence. The triage ratchet moves to
  959 — its own bump was among the writes the volume's drop lost, so the chain
  is re-stated whole. Next: the Gemini family.

- Phase 13 — the Copilot family, and the two gaps it closed. Verification found
  most rows to be mappings onto the port's `Client` + `CompletionModel` +
  catalogue-wire split, but two were real. **Routing** used a fixed list of
  codex model names where upstream asks whether the model's *name* contains
  `codex`, so a codex model the build had never listed would have taken the Chat
  route against the editor's Responses endpoint — `codex_model?` now states
  upstream's rule, and the unused `CODEX_MODELS` constant (whose only test was a
  tautology) is gone. **The chat route's wire options** (`with_strict_tools`,
  `with_tool_result_array_content`, upstream `CopilotWire`'s opt-ins) had no way
  in; `CompletionModel` now carries both and passes them to `ChatWire`.
  Coverage: two new cells in `spec/crig/providers/copilot_wire_model_spec.cr`,
  red first. The triage ratchet moves to 1,004. Next: the Anthropic family.

- Phase 13 — the Cohere family, the first provider family closed. Verification
  found no behavior gap: every `missing` row has a ported counterpart
  (`CohereConfig`, `Chat`, `Embeddings`/`with_input_type`, `ImageEmbeddings`,
  both decoders, the nine streaming events and six delta carriers, the
  `FloatEmbeddings`/`ImageEmbeddingReply` replies), and every upstream cell maps
  to a cohere cell, so the 34 rows now name their homes. `EmbedReply` stays
  `partial` (the reply/error-envelope split is modeled inline in
  `EmbeddingsDecoder` rather than as a typed event). With it came one
  correction: the chat wire's spec header still claimed the wire refused
  streamed requests and registered a divergence that `plans/v43.md` had already
  closed. The triage ratchet moves to 1,037. Next: the Copilot family.

- Phase 13 — the tool-context cluster, and the two gaps it uncovered. The
  value surface of `ToolContext` was already ported, so its 25 migrated cells
  now name `spec/crig/tool/context_spec.cr`, with the ones about a *serialized*
  context marked `partial` (the port's context is not a document). Two real
  gaps were fixed: `ToolContext#inspect` rendered every value through the
  default form, where upstream's `Debug` prints the slot keys only — a host
  could log host data; and `tool/result.rs`'s `into_result` and `with_output`
  were missing, the second being how a host rewrites what the model reads while
  keeping the failure it received. Coverage: one new cell in
  `spec/crig/tool/context_spec.cr` and two in
  `spec/crig/tool/result_spec.cr`, red first. The three layers the port cannot
  express yet — dispatch scopes, the published-context handshake and tool
  liveness (13 rows) — are registered in Phase 12's deferred list. The triage
  ratchet moves to 1,071. Next: the provider families, starting with Cohere.

- Phase 13 — the wire fold's writer surface, and the tool context's emptiness.
  `operation/completion.rs` turned out to be a mapping, not a gap: the port's
  `Operation::Turn` has upstream's every part, operation and carrier (the part
  handle replaced by a slot index), so its 27 rows now name `Turn`, `Seal`,
  `Finish` and `Operation::Completion` with the cells that drive them. One real
  divergence came from `tool/context.rs`: `ToolContext#empty?` asked only the
  inbound map while upstream's `is_empty` checks both, so a context holding
  only published result metadata read as empty — it now checks both, with
  `#size` still counting inbound values as upstream's `len` does. Coverage:
  `spec/crig/tool/context_spec.cr` (a new cell, red first). The triage ratchet
  moves to 1,130. Next: the rest of `tool/context.rs` and the tool clusters,
  then the provider families.

- Phase 13 — the rest of `src/completion/`, whose group is now fully triaged.
  The eight `completion/request/tests.rs` cells were already covered by
  `request_validation_spec.cr` and `usage_presence_spec.cr`, and the method-form
  rows had landed counterparts, so these were re-points — except one real gap:
  `ToolDefinition`'s constructor accepted an empty name, which upstream's
  `ToolName` argument makes impossible, so a definition with no name (a tool the
  model can never call) could reach the wire. It now refuses one, while a stored
  definition still decodes through its plain `name` field as upstream's struct
  does. Coverage: `spec/crig/completion/tool_definition_spec.cr` (3 cells, red
  first). The triage ratchet moves to 1,159. Next: `operation/completion.rs`'s
  fold surface, the last big `src/` cluster.

- Phase 13 — the request builder's plain-value cells, and the provider-tool
  ordering they exposed. Porting `completion/request/plain_value_tests.rs`'s
  builder cells (`spec/crig/completion/request_builder_plain_value_spec.cr`,
  10 cells, red first) found that provider-hosted tools could not be replaced:
  the builder merged them into `additional_params` at `build`, so a later
  `additional_params` naming `tools` still sent them and a `nil` re-materialized
  them. `Request.provider_tools_in_params` now appends a hosted tool where
  upstream does — as the tool is added — and the builder drops its list when a
  payload names `tools`, so a later payload replaces or clears them. The two
  preamble cells stay unported and are **registered in Phase 1's deferred
  list**: the port keeps the preamble as a field rather than inserting a system
  message, so a second `preamble` collapses to the last instead of adding a
  system turn ahead of the first. The triage ratchet moves to 1,173. Next: the
  rest of the ledger's triage, a family at a time.

- Phase 13 — the message helpers, and the accessor rows behind them. Three
  upstream helpers had no port counterpart:
  `Message.ordered_assistant_content`, `Message.canonical_streamed_choice` and
  `Message.tool_results` are now ported in
  `src/crig/completion/message_helpers.cr` (a file of their own, so the message
  types and the helpers that assemble them stay separate), with
  `spec/crig/completion/message_helpers_spec.cr` (4 cells, red first) — they are
  characterization, since upstream ships the helpers without cells. The other
  23 rows were stale: the behaviour had landed under another name
  (`Message#replays_to` for `replayable_to`,
  `CompletionRequest#system_instructions`, `Usage#is_reported?`,
  `FinishReason#no_answer_message`, `ToolCall#result`, `SealedReasoning`) or in
  the already-ported `cache_cost.rs`/`handle.rs` pair (`CacheCost`/`CacheRates`
  arithmetic, `ModelRef`), so each now names its landed cell. The triage ratchet
  moves to 1,185. Next: the rest of the ledger's triage, a family at a time.

- Phase 13 — the message-identity family, and the two invariants it registered.
  The port carried identity as ordered parts (`ToolCall#id`, an optional
  `ProviderCallId`, `wire_call_id`) rather than upstream's tagged `CallId`, and
  the one piece of behaviour missing from it was `ToolCall#result`: a result is
  now built from the call it answers, copying its id, provider slots and name,
  so the pair cannot drift. `spec/crig/completion/tool_call_identity_spec.cr`
  (4 cells, red first) covers it with the provider-id, dual-wire, local
  round-trip and empty-correlator cells from `message/tests.rs`. Two invariants
  upstream states in its types are **registered in Phase 1's deferred list**
  rather than half-ported: a tool name is never empty (only `ToolResult`
  refuses one today, and the streamed delta's placeholder `ToolFunction.new("",
  …)` blocks moving the rule onto `ToolFunction`), and a legacy `ToolCall`
  carrying a bare `call_id` beside `id` still parses (the identity migration
  onto `ProviderCallId` is unfinished). The triage ratchet moves to 1,211.
  Next: the rest of the ledger's triage, a family at a time.

- Phase 13 — the request builder's shadowed typed fields. A passthrough
  parameter that names a typed field was sent beside the typed one with no
  signal, so a caller's `additional_params` could override `temperature`,
  `max_tokens`, `tool_choice`, `model` or `tools` invisibly. Upstream's
  `shadowed_typed_fields` (#2600) now reports the intersection with the fields
  the request sets, and every builder setter warns with upstream's two
  wordings — the provider decides how `tools` and `response_format` combine,
  the rest it overrides — with `tools` warning once, when the first tool
  arrives. Coverage: `spec/crig/completion/shadowed_typed_fields_spec.cr`
  (6 cells; the intersection cell ported from `request/tests.rs`, the rest
  captured through `Log.capture`). The triage ratchet moves to 1,237. Next: the
  rest of the ledger's triage, a family at a time.

- Phase 13 — the completion response's plain-value accessors. `CompletionResponse`
  had no `text`, `reasoning`, `tool_calls` or `message`, so every caller
  filtered `choice` itself while upstream reads a turn back through those four
  (`completion/request.rs`, #2600). They are ported with the `reasoning_text`
  helper they need: text parts and reasoning text/summaries join in order with
  no separator and encrypted or redacted reasoning contributes nothing (the
  port's newline-joined `Reasoning#display_text` stays the telemetry form), the
  calls come back in order, and an empty choice is no turn at all. Eight ledger
  rows now name it — `request.rs::{text, tool_calls, reasoning}`, whose
  `reasoning` row had been mis-triaged as a move from xAI, and the five
  `request/plain_value_tests.rs` cells. Coverage:
  `spec/crig/completion/plain_value_spec.cr` (5 cells). The triage ratchet
  moves to 1,239. Next: the rest of the ledger's triage, a family at a time.

- Phase 13 — the ledger's `WireIds` and adapter-pairs triage, and the four gaps
  it uncovered. Thirteen rows became `ported`: the `WireIds` family
  (`providers/internal/wire_ids.rs`, already in
  `src/crig/providers/internal/wire_ids.cr` with
  `spec/crig/providers/internal/wire_ids_spec.cr`), and the four
  `full_request_preserves_typed_tool_pairs_across_turns` cells, which were
  **not** stale — porting them (upstream `wire_ids/tests.rs`'s
  `adapter_request`/`assert_adapter_pairs` as `spec/support/adapter_pairs.cr`,
  driven through Anthropic's Messages wire, Cohere's Chat wire, Gemini's
  Interactions builder and OpenAI's Responses wire in
  `spec/crig/providers/adapter_pairs_spec.cr`) fixed real divergences: a
  replayed Responses call states the provider's `call_id`/`fc_…` item id or
  rig's wire id instead of refusing a call with no provider identity
  (`OpenAI.function_call_identity`, `ToolResult#wire_call_id`) and writes `id`
  only for a native `fc_…` id; a Gemini tool result is answered by
  `call.wire()` instead of refused; Gemini's Interactions builder splits history
  system messages into `system_instruction` and runs `WireIds` over its turns;
  and `Content#to_json` writes variants inline (`#[serde(tag = "type")]`)
  instead of nesting them under a second object. A new
  `spec/crig/ledger_triage_spec.cr` ratchets the re-base's own triage markers
  (1,293 → 1,246). Next: the rest of the ledger's triage, a family at a time.

- Phase 9 — the OpenAI Chat wire's stored form, the last piece of the
  wire-storage thread. `ChatWire` held its dialect's facts as separate fields —
  the provider's name, base URL, quirks, the host's headers, the request-id
  header, the sub-route and Azure's `api-version` — so storing it would have
  written a credential. It now holds `OpenAIConfig` and derives all of them,
  builds the headers inside `encode` (the configuration's first, then a host
  envelope stamped with `with_headers`, the port's stand-in for upstream's
  `encode_with_headers` closure), and stores upstream's field set
  `{provider, model, strict_tools, tool_result_array_content, prompt_caching}`.
  The 12 legacy dialect providers that build it gained a `#config` returning
  `OpenAIConfig.with_key(dialect, credential).with_base_url(...)` — Azure maps
  its key/Entra child to an auth header and carries `api-version`, Hugging Face
  carries the sub-route — and `OpenAI::CompletionModel` now reads its wire from
  `CompletionsClient#config`, retiring the three `supports_*` flags it
  duplicated from the dialect. Coverage:
  `spec/crig/providers/openai/wire/wire_storage_spec.cr` (two new cells: the
  stored shape with reload-and-re-encode parity, and the calling client's
  envelope staying out of the stored form), plus the `chat_*` wire cells, the
  dialect provider cells and the cassette cells, which now build their wires
  through a configuration (`spec/support/chat_wire.cr` states a dialect inline
  for the cells that need one outside the registry). Next: the ledger's
  remaining triage (Phase 13's first sub-item).

- Phase 8 — the cache book's I/O. `CacheBook#prove` keeps a checkpointed lease
  only if Google still has a cache under that name whose display name ends with
  the lease's short digest — otherwise the lease is forgotten as `Lost` — and
  `#close` deletes everything still held and retires it, counting a `403`/`404`
  as already deleted and warning on any other failure. Both take the port's
  `CachedContentClient` instead of upstream's transport-generic
  `Model<CachedContents, T>`, since it already owns its transport.
  `ProviderError#cache_expired?` was added for the "already gone" test, beside
  the existing `retryable?`/`refusal?` predicates. Coverage:
  `spec/crig/providers/gemini/caching/cache_book_io_spec.cr` (3 cells against a
  stub resource client). Next: the `Caching` transport that applies a plan.

- Phase 8 — Gemini's cache book, the decision half of automatic caching.
  `AutoCache` pins the policy (TTL 3,600s, implicit floor/ceiling 4,096/16,000,
  minimum cache 1,024 tokens, minimum gain 256, cached-read 0.1, storage
  0.5/0.75 an hour); `CacheEvent`/`CreatedCache`/`CacheReport` are what the book
  emits, with `to_cache_cost` billing created tokens as writes plus token-hours.
  `CacheBook#plan` is upstream's ski-rental: a prefix cache is made only once a
  second conversation shares the prefix (a cache read once never pays); a
  conversation cache rolls once the input premium covers the new cache and its
  storage, holding everything but the newest content; above the implicit ceiling
  while implicit caching serves the book stays inline instead of paying twice;
  a refused creation is not retried until the line grows past it by `min_gain`;
  and a cache that would expire before the line's next call is extended (twice
  the longest gap, capped at 81 minutes). Coverage:
  `spec/crig/providers/gemini/caching/cache_book_spec.cr` (12 cells on an
  injected clock). Next: the `Caching` transport, which applies a plan and adds
  `prove`/`close`.

- Phase 8 — Gemini's automatic-cache request math. `Caching::RequestBody` reads
  a `generateContent` body's bytes and nothing else: `parse` separates the
  prefix (`systemInstruction`, `tools`, `toolConfig` in their fixed order), the
  contents and the rest, keeping each value's **exact source bytes**;
  `digests` hashes the model and prefix once and then each content boundary, so
  a request finds the longest cache the book already holds; `estimate` counts
  tokens as bytes over four after scrubbing thought signatures; `is_user_text`
  tells a user's new turn from a tool result; and `stripped`/`cache_body` build
  the two bodies a cached request needs, in upstream's field order. Upstream
  takes raw values from serde; the port scans them in `Caching::RawJSON`,
  because `JSON::PullParser#read_raw` re-emits what it parsed rather than the
  source span. Coverage:
  `spec/crig/providers/gemini/caching/request_body_spec.cr` (11 cells, written
  as characterization from the Rust — upstream ships no unit tests for the
  file). Next: the stateful `CacheBook`, then the `Caching` transport.

- The parity ledger is re-based on the pinned v0.43 tree and gated. It had been
  keyed to `v0.42.0` while the target was v0.43.0, so only 39% of its rows
  matched: 2,362 named symbols v0.43 no longer had, and 2,188 v0.43 symbols had
  no row at all. The re-base carried 1,622 rows untouched, recovered 807 as
  moves (`Moved upstream in v0.43: was <old id>`), marked 1,293 `missing` with a
  triage note, and dropped the 2,272 rows belonging to deleted v0.42 symbols —
  their record is `v43_delta_triage.tsv` plus git history. `crystal_refs` were
  repaired as well: absolute paths from the old checkout made repo-relative, `-`
  placeholders dropped, and 379 rows whose only evidence was the split
  `spec/crig_spec.cr` demoted to `in_progress` with the reason written into the
  row. `make inventory` now runs `check_port_inventory.sh`, which fails on a
  duplicate/invalid row, a stale id, an unmentioned upstream symbol, **and** a
  `crystal_refs` file that does not exist; it is part of the Definition of Done
  and the gate baseline. The same check and the current-state-ledger rule went
  into the `crystal_forge` skills (`472c645`), where the checker had the same
  blind spot.

- Phase 11 — provider-response normalization lands, closing the phase. All three
  upstream `provider_response_tests.rs` files are ported
  (`spec/crig/{transcription,image_generation,audio_generation}/provider_response_spec.cr`),
  each pinning the same four shapes through the unified `ProviderError`: a
  preserved JSON body with no status, a transport rejection keeping its
  status/body/JSON, and the two variants (a provider diagnostic, an unrelated
  `Response`) that report no reply at all. The three retirement commits had left
  the inventory naming 22 retired files (`*_model.cr` adapters, their specs, and
  the deleted `media_error_spec.cr`); those pointers are re-pointed at the live
  media factories, media cells and the new provider-response specs. Phase 13's
  ledger item now states the remaining debt exactly: 522 rows still name the
  long-split `spec/crig_spec.cr`.

- Phase 11 — the audio-generation capability traits are retired, closing the
  item. `Crig::AudioGenerationRequestBuilder` is model-free
  (`new(text, voice)`, speed defaulting to 1.0, as upstream), callers hand the
  built request to the model's `call`, and `send`/`send_async` went with the
  trait. Retired with them: `Crig::AudioGenerationModel`/`…Dyn`/`…Handle`,
  `Crig::AudioGenerationClient(M)`/`…ClientDyn`, the dynamic builder's audio
  arm, the six providers' `audio_generation_model` adapters, and
  `Crig::AudioGenerationError` (nothing raised it once the adapters went).
  xAI's `TTS_1` id moved to `xai/model_ids.cr`, since its adapter file was the
  constant's last home. `spec/crig/media_error_spec.cr` retired whole — its
  subject was the three legacy media errors, and `ProviderError`'s header
  retention is pinned by Phase 4's cells. **No legacy media model trait
  remains** at that point; provider-response normalization followed in the next
  commit.

- Phase 11 — the image-generation capability traits are retired too, the same
  way as transcription's. `Crig::ImageGenerationRequestBuilder` is model-free
  (`new(prompt)`, dimensions defaulting to 256x256, as upstream), callers hand
  the built request to the model's `call`, and `send`/`send_async` went with the
  trait. Retired with them: `Crig::ImageGenerationModel`/`…Dyn`/`…Handle`,
  `Crig::ImageGenerationClient(M)`/`…ClientDyn` and its
  `custom_image_generation_model` helper, the dynamic builder's image arm, the
  providers' `image_generation_model` adapters, and `Crig::ImageGenerationError`
  — Venice's port-era `to_crig_response` was its last raiser, and upstream's
  Venice reply is a typed document with no conversion. Coverage:
  `spec/crig/image_generation_spec.cr` and `spec/crig/request_builder_spec.cr`
  (now pinning upstream's default dimensions), the per-provider media cells, and
  the three image examples driving the model-free builder through real wires.
  Next: audio generation, the last family.

- Phase 11 — the transcription capability traits are retired. Upstream v0.43
  has none: a client's factory returns `Model<Op>`, and the request builder
  names no model. So `Crig::TranscriptionRequestBuilder` is model-free
  (`new(data)`, `load_file`, the setters, `build`), callers hand the built
  request to the model's `call`, and the trait, its `*Dyn`/`*Handle` twins,
  `Crig::TranscriptionClient(M)`, the dynamic builder's transcription arm, the
  eight providers' `transcription_model` adapters and `Crig::TranscriptionError`
  all went with it. What stays: the providers' `transcription(model)` factories,
  `TranscriptionResponse`, and the port-era dynamic `Client::Builder`/
  `Capabilities` surface, whose transcription arm is simply gone. Coverage: the
  builder table plus the per-provider media cells, with the example spec driving
  the model-free builder through a real wire. Next: the same for image, then
  audio.

- Phase 11 — Gemini transcribes and generates images on wires of its own.
  Both are `POST /v1beta/models/{model}:generateContent?key=…`: transcription
  sends the audio inline, base64-encoded, under a transcription system
  instruction (with `additional_params` as the generation config and a request
  temperature outranking it); image generation sends the prompt as a text part
  with `responseModalities: ["IMAGE"]` and the aspect ratio the dimensions
  imply, deep-merging `additional_params` last. The decoders read the first
  candidate's visible text and first non-thought image part, stamping the
  reply's `modelVersion`/`responseId` and Gemini's normalized usage. Two shared
  shapes grew to match upstream: `GenerationConfig#response_modalities` with the
  `ResponseModality` enum, and `Part` now serializing `thought: false` rather
  than omitting it. Upstream's test files are ported whole (the recorded
  `generateContent` request, the image body and its additional-params
  override, the first-non-thought-image decode, the text-only rejection, the
  blocked-prompt document and the recorded nano-banana reply) plus four
  integration cells. One narrow, documented divergence: the audio MIME type
  comes from a container table with upstream's `audio/mpeg` fallback instead of
  the `mime_guess` crate. Next: retire the compatibility traits.

- Phase 11 — Hugging Face, the last `openai_vendor!` media provider, runs
  transcription and images on the shared wires. `config` carries the sub-route;
  `model_is_modality_path` addresses the model as `{base}/{model}`, and the
  wire's `modality_uri` refuses every backend but `hf-inference` with
  `"<endpoint> endpoint is not supported yet for <route>"` (the legacy models
  duplicated that gate by hand). Retired as upstream's own shapes: the v0.42
  `{"inputs": base64}` transcription body (upstream sends the shared multipart
  body, model field included), the `/hf-inference/models/` prefix on modality
  URLs (upstream resolves `{base}/{model}`), and the now-unused
  `HuggingFace::ApiResponse` reader. Coverage:
  `spec/crig/providers/huggingface/client_media_spec.cr` (4 cells), the router
  path cell realigned, and Phase 4's Hugging Face error cell on the unified
  `ProviderError`. Next: Gemini's own media wires.

- Phase 11 — xAI, Hyperbolic and Venice run their media on the shared wires.
  All three are `openai_vendor!` upstream, so each client gained `config` and
  the factories, and its builder adapters delegate. xAI: `/v1/images/generations`
  with `aspect_ratio` and no `size`, `/v1/tts` with no model and the `eve`
  default voice, both stamped by `x-request-id`. Hyperbolic:
  `/v1/image/generation` with `model_name` and the `images` envelope, and
  `/v1/audio/generation` addressed by *language* with the audio base64 inside
  JSON. Venice: `/audio/transcriptions` and `/audio/speech` on the shared
  bodies relative to its `/api/v1` base, and `/image/generate` with
  `width`/`height` answered by bare base64 payloads. Venice's transcription was
  an `OpenAI::TranscriptionModel` on an `OpenAI::Client` and reported
  `provider: "openai"`; it now reports `venice`. Retired rather than carried
  (divergence bar): the xAI/Hyperbolic reply envelopes and their hand-written
  `post_json`/`build_uri` helpers, Venice's `ImageGenerationRequest`/
  `AudioGenerationRequest`, and Venice's `af_sky` default voice — upstream's
  `SpeechBody::OpenAi` sends the caller's voice verbatim. Coverage:
  `spec/crig/providers/{xai,hyperbolic,venice}/client_media_spec.cr` (14 cells)
  and Phase 4's Hyperbolic error cell moved to the unified `ProviderError`.
  Next: the provider-specific Gemini/Hugging Face paths.

- Phase 11 — OpenRouter, Groq and Mistral transcribe through the shared wire,
  and OpenRouter speaks through it too. All three are `openai_vendor!`
  upstream, so each client gained the media factories and its builder adapter
  now delegates: Groq posts multipart to `/openai/v1/audio/transcriptions`,
  Mistral to its own `/v1/audio/transcriptions`, and OpenRouter sends the
  dialect's base64 `input_audio` JSON body; OpenRouter's speech uses the shared
  body at `/api/v1/audio/speech` and no longer injects `response_format`,
  matching `SpeechBody::OpenAi`. The media wires gained `with_headers` — the
  hook the porting gotchas already prescribed — so the gateway's three app
  identity headers reach both requests. `x-request-id` and
  `mistral-correlation-id` stamp the response and the canonical span, token
  usage normalizes only where the reply is tagged, and every refusal is the
  unified `ProviderError` (Phase 4's OpenRouter cell moved to it). Mistral's
  segments, speaker ids and audio seconds stay readable on `raw` — upstream's
  module doc says so — and the port's v0.42 typed reply was retired rather than
  kept as extra surface. Coverage:
  `spec/crig/providers/{openrouter,groq,mistral}/client_media_spec.cr` and the
  three `*_model_spec.cr` adapter cells (13 cells); the legacy
  `spec/crig/providers/mistral_transcription_spec.cr` folded into the Mistral
  cells, and Mistral's two v0.42 typed-reply cells retired with the type
  (v0.43 keeps identifiers only). Next: xAI/Hyperbolic/Venice.

- Phase 11 — Azure's production media paths use the three shared wires and
  driver. Client factories and thin builder adapters preserve deployment
  routing and API-key/Entra authentication; the manual media HTTP paths are
  retired. The speech API version is configurable on client/builder and reads
  its own environment variable/default. Language, token usage, provider/raw
  metadata, canonical spans and unified errors have integration coverage.
  Upstream's AZURE dialect leaves request-id selection unset, so response ids
  remain nil while failure headers preserve `apim-request-id`. Coverage: five
  new client cells, three split model cells and the Phase 4 error cell.
  Next: OpenRouter/Groq/Mistral transcription and OpenRouter speech.

- Phase 11 — OpenAI's production media paths use the three wires and the
  driver. The new client factories expose driver models directly; existing
  builder adapters delegate to them. The three manual HTTP implementations
  were retired, model types and specs split into their own files, and the
  canonical spans receive transport request ids on unary success/failure.
  `Call` is a class to preserve upstream's mutable-call instrumentation.
  Six client integration cells plus the seven existing model cells and one
  call-reference regression pass. Next: Azure's three media paths.

- Phase 11 — the speech wire. `OpenAIConfig#audio_generation(model)` builds
  `Wire::Speech`, and `SpeechBody` (on the dialect's quirks) names both the body
  and the reply shape: OpenAI's `{model, input, voice, speed}`, xAI's
  `{text, voice_id, language}` at `/v1/tts` with `eve` as the default voice and
  no model, and Hyperbolic's `{language, speaker, text, speed}` (the model
  handle IS the language tag) answered with `{"audio": "<base64>"}` rather than
  the audio bytes. `additional_params` merge last, and the URL carries the
  speech endpoint's own `api-version` (`#speech_api_version`: the audio-specific
  one when set, else the general one), which is what Azure's
  separately-versioned route needs. Coverage:
  `spec/crig/providers/openai/wire/speech_wire_spec.cr` (12 cells; three ported
  from `wire/modality/tests.rs`'s `the_xai_speech_body_differs_from_openais`,
  `azure_speech_carries_its_own_api_version` and
  `the_hyperbolic_speech_body_and_reply_differ_from_openais`). Hyperbolic's
  decoder requires canonical standard Base64 (including padding and trailing
  bits), matching upstream rather than Crystal's permissive decoder.

- Phase 11 — the image-generation wire. `OpenAIConfig#image_generation(model)`
  builds `Wire::Images`, and `ImageBody` (on the dialect's quirks) names both
  the body and the reply shape: OpenAI's `{model, prompt, size}` with no
  `response_format` (its schema rejects the field; `additional_params` reach
  it), xAI's `{model, prompt, response_format: b64_json, aspect_ratio: 1:1}`
  with no `size`, Hyperbolic's `{model_name, prompt, height, width}` answered
  with `images[].image`, Venice's `{model, prompt, width, height}` answered with
  bare base64 strings in `images` beside its `id`/`timing`, and the Hugging Face
  router's `{inputs, parameters: {width, height}}` with the model in the URL,
  answered with the raw image bytes (`raw` stays null). `additional_params`
  merge last, so a caller can override what the body derives; the decoder fails
  a reply that names no image (`missing image data`) or a non-base64 payload,
  both as response failures. Coverage:
  `spec/crig/providers/openai/wire/image_wire_spec.cr` (8 cells; the xAI cell is
  ported from `wire/modality/tests.rs`'s
  `the_xai_image_body_and_reply_differ_from_openais`).

- `fc769dd` Phase 11 — the transcription wire. `OpenAIConfig#transcription`
  builds `Wire::Transcriptions`: OpenAI's multipart upload with `model` in the
  form (never on Azure, whose deployment is in the URL) and `file`, `language`,
  `prompt`, `temperature`, `additional_params` as form fields in order, or
  OpenRouter's JSON `input_audio` body with `audio_format_of` and a refused
  top-level prompt; `additional_params` must be an object on either body. The
  decoder normalizes a token-billed usage and leaves a duration-billed one
  unreported. Coverage:
  `spec/crig/providers/openai/wire/transcription_wire_spec.cr` (8 cells).

- `bdf04c5` Phase 10 — the finite-ranking cells and literal PDF strings, which
  close the phase. `spec/crig/vector_store/ranking_spec.cr` ports upstream's
  `top_n_ranks_document_by_best_finite_embedding` (a document owning a finite
  and a zero-magnitude/NaN embedding is ranked by the finite one, score pinned
  finite at `1.0`) and its sibling `top_n_excludes_non_finite_similarity` (a
  degenerate-only document is absent without any threshold); `ranked_results`
  already did both, so the cells are characterizations. The PDF extractor now
  decodes literal-string operands in `Tj` and `TJ` (nested parens, `\(` `\)`
  `\\`, `\n` `\r` `\t` `\b` `\f`, octal `\ddd`, line continuations) and
  re-maps single-byte `ToUnicode` codes, so `file-id-verifiers.pdf` extracts
  upstream's three verifier lines instead of the empty strings the cell used to
  accept; a generated-PDF cell pins the escapes and the `TJ` mixture. The
  extractor stays a content-stream operator walk rather than lopdf's full text
  extractor (documented divergence). `shards update` refreshed the dependencies
  (pdfbox included) without committing `shard.lock`. Coverage:
  `spec/crig/vector_store/ranking_spec.cr` (2 cells) and
  `spec/crig/loaders_spec.cr`.

- `2ff11c5` Phase 10 — the vector-search builder accepts any additional params.
  `VectorSearchRequestBuilder#additional_params` takes any JSON value without
  validation, as upstream does; the port's non-object rejection is gone. The
  rest of the request surface (`Filter#satisfies`, `try_interpret`,
  `SqlCondition`) was already at parity and covered. Two divergences are
  registered: the required fields are a run-time `BuilderError` (no type-state
  in Crystal), and `LSH` uses `Float64` projections with a deterministic seeded
  RNG (upstream uses `f32`/`fastrand`). Coverage:
  `spec/crig/vector_store/request_builder_spec.cr` (3 cells).

- `8be5a22` Phase 10 — the vector store's WASM bounds and insert trait.
  `VectorStore::InsertDocuments(D)` ports the insert contract (empty-list
  behavior stays backend-dependent), and it plus `VectorStoreIndex(M, D)`
  include the port's send/sync markers, which `InMemoryVectorStore` and
  `InMemoryVectorIndex` inherit. Coverage:
  `spec/crig/vector_store/wasm_bounds_spec.cr` (3 cells) — the trait markers,
  their propagation, and the insert contract.

- `5f0ff75` Phase 10 — a vector store failure's report.
  `Crig::VectorStoreError#report` classifies each variant (a wrapped embedding
  failure keeps the inner report and restates its message and chain; `json`,
  `provider`, `request`, `response`, a preserved `provider_response` with its
  status/body/headers, and `http` for a response-less transport).
  `ErrorReport` gained `with_message`/`with_source_chain`, and
  `HttpClient::Error` carries its erased client error as the exception's cause
  (protocol/invalid-header failures their detail) so the chain reaches what the
  client lost. Coverage: `spec/crig/vector_store/error_report_spec.cr` (5
  cells) — the five upstream `error/tests.rs` cells, including the 13-status ×
  10-body reply matrix.

- `c80c82d` Phase 6 — the near-miss completion-parent warning, closing the
  phase. `Telemetry.warn_incomplete_completion_parent` warns once per callsite
  when a span declares the marker but misses a required field (naming the
  marker and the missing fields), is silent for Adopt/NotAParent, and
  `SpanBuilder#adopt_completion_parent` calls it; `reset_near_miss_warnings`
  clears the process-global budget for a test. The adoption/near-miss/tool-use
  test item is closed (the tool-use cell already existed in
  `spec/telemetry_tool_use_spec.cr`), and the non-completion modality spans are
  registered in Phase 11's deferred list. Coverage:
  `spec/crig/telemetry/completion_parent_warning_spec.cr` (2 cells).

- `e81e42e` Phase 6 — `messages_for_telemetry` and the agent's DTO recording.
  `CompletionRequest#chat_history_with_documents` places the documents' message
  after any leading system messages (upstream `insert_after_leading_system`),
  `messages_for_telemetry` is that view, and xAI's private copy of the helper
  is deleted in favour of it. The agent runner now records the
  semantic-convention DTOs — input from `messages_for_telemetry` (documents
  included), output through `Span#record_model_output(content, enabled)` —
  replacing its own role/content JSON builders. Coverage:
  `spec/crig/completion/messages_for_telemetry_spec.cr` (5 cells) and the
  extended runner cells in `spec/crig/telemetry_spec.cr`.

- `9a024c7` Phase 6 — the semantic-convention content DTOs.
  `Telemetry::SemanticContent.input_messages`/`output_messages` state the
  conversation and reply in the GenAI shapes (text, tool_call,
  tool_call_response, reasoning, and the media parts uri/file/blob), with the
  output's finish reason `tool_call` or `unknown` — never a clean stop the
  normalized content cannot prove. `Telemetry::Span` gained opt-in
  `record_model_input(messages, enabled)`/`record_model_output(content, enabled)`.
  Truncated-stream retryability was marked done (the unified error already
  treats `Truncated`/`StreamEnded` as retryable). Coverage:
  `spec/crig/telemetry/semantic_content_spec.cr` (8 cells).

- `5e4a695` Phase 6 — the OpenAI Responses wire's observation projector.
  `ResponsesProjection` reads the unary response object and a stream event's
  nested `response` (usage, `status` as the finish reason unless
  `in_progress`/`queued`, `incomplete_details.reason` as the verdict detail,
  model and id) and an `error` event's envelope, preferring the nested `error`
  object over the event's `code`/`message`. `Responses#encode` carries it, and
  a JSON-null `usage`/details field is now absent in all three projectors
  rather than an all-nil snapshot. Coverage:
  `spec/crig/providers/openai/wire/responses_projection_spec.cr` (9 cells) plus
  a null-usage cell in the Chat and Messages specs.

- `4c71f7e` Phase 6 — the Anthropic Messages wire's observation projector.
  `Providers::Anthropic::Wire::MessagesProjection` reads the unary reply and
  the `message_start`/`message_delta`/`error` events: fields nested in
  `message` when a stream carries them, the payload's own usage over the nested
  message's, `delta.stop_reason` as the terminal reason,
  `cache_read_input_tokens` and `output_tokens_details.thinking_tokens`, and no
  invented total; a `message_start` is already a verdict because it names the
  model, so its id rides on that event. `Messages#encode` carries the
  projector. Coverage:
  `spec/crig/providers/anthropic/wire/messages_projection_spec.cr` (8 cells).

- `68bf430` Phase 6 — the OpenAI Chat wire's observation projector.
  `Providers::OpenAI::Wire::Chat::Projection` reads a reply's or chunk's usage
  snapshot (prompt/completion/total, cached and reasoning details), the verdict
  (finish reason with the model that rode on it), the response id and any
  in-band error envelope, scrubbing every forwarded string; a delta without a
  finish reason is not a verdict and leaves its id for the terminal one.
  `Observe::ObservedError` and `Observe.lenient_count` are the shared pieces,
  and `ChatWire#encode` carries the projector so buffered and streamed replies
  are both observed. Coverage:
  `spec/crig/providers/openai/wire/chat_projection_spec.cr` (8 cells).

- `428b78a` Phase 6 — the observing transport and `Encoded`'s projector hooks.
  `Encoded#with_projection`/`with_analysis_only` carry a wire's projector and
  analysis-only predicate; `Crig::Observe::ObservationSink` exposes
  `emit`/`provider`/`scrub` and writes `AdapterEvent` facts (provider verdict
  with response id, cumulative usage, error envelope).
  `ObservingTransport(T)` decorates any transport: each read reply becomes an
  `AttemptObservation` with the declared route (else the concrete path),
  status, request id and projected facts; analysis-only frames are projected
  without advancing the frame position; a failed reply's body is projected and
  its boundary recorded; an unread reply records no attempt. Upstream's
  effect-bus delivery is a documented divergence (the attempts are values).
  Coverage: `spec/crig/observe/observing_transport_spec.cr` (7 cells).

- `6938a28` Phase 6 — opt-in content telemetry for completion spans.
  `CompletionRequest#record_telemetry_content` is off by default, set with
  `record_content_telemetry`, carried through every later builder step and
  `replayable_to`; `system_instructions` names the leading system message's
  text, else the preamble. `Telemetry.system_instructions_json` emits the
  semantic-convention `[{"type":"text","content":"…"}]` only when enabled,
  `SpanBuilder#system_instructions` records it as an initial completion-span
  field, and `Operation::Completion#fold` reads it off the request. Coverage:
  `spec/crig/completion/request_spec.cr`, the span-builder opt-in cells and the
  completion-fold cells in `spec/crig/operation/traced_spec.cr`.

- `e5f03b6` Phase 6 — the observation boundary and `Traced` spans.
  `Crig::Observe::AdapterErrorBoundary` classifies a typed transport failure by
  its HTTP kind and `ProviderError#boundary` maps the unified classification
  (JSON/response → decode, provider/provider-response → the provider's reply,
  everything else → request); the report goldens now assert the boundary
  column. `Crig::Telemetry::SpanBuilder` builds the canonical
  `crig::completions`/`crig::modalities` span with its declared fields and
  adopts a conforming completion-parent span. `Crig::Operation::Traced`
  records the folded response's id, model and usage on the call's span, and
  Embedding/ImageEmbedding, Rerank and Completion (through its `Turn`, named
  `chat`/`chat_streaming`) all record there. Coverage:
  `spec/crig/observe/adapter_error_boundary_spec.cr`,
  `spec/crig/telemetry/span_builder_spec.cr`,
  `spec/crig/operation/traced_spec.cr` and the extended provider-error cells.

- `07455ac` Phase 9 — typesafeai's question DSL, the crate's last slice.
  `Choice<T>`/`Score<L>`/`DynamicScore`/`Noul` validate their shape at
  construction (2–255 choice labels whose own spelling round-trips, 2–10
  unique score variants, a noul's optional `true`/`false` criteria, and
  instructions/descriptions that are a string, object, array or null) and
  decode a validated answer into `ChoiceAnswer<T>`/`ScoreAnswer<L>`/
  `DynamicScoreAnswer`/`NoulAnswer`. `Query` composes with
  `named`/`join`/`map` over `NamedQuery`/`JoinedQuery`/`MappedQuery`, plus
  the runtime `QuestionMap<Q>` and `DynamicQuery`;
  `Validation.request_ids`/`response_ids` read the question/answer object key
  by key, so a repeated id is refused before it can be collapsed, and
  `Request#questions_raw` keeps the text that makes the request side
  observable. `Evaluate.call` sends the validated set and returns
  `EvaluationResult<A>`. The recorded triage, structured and rounded
  fixtures are copied to `spec/fixtures/typesafeai/`. Coverage:
  `spec/crig/providers/typesafeai/{choice,score,dynamic_score,noul,query_composition,dynamic_query,typed_evaluation,recorded_queries}_spec.cr`
  (52 cells across the directory), including the asymmetric-label,
  non-string-label, duplicate-id, score-vs-distribution, description-shape,
  missing/extra-reply-id and both recorded-batch cells. Divergences are
  documented in `plans/v43.md` (associated types, serde derive, `BTreeMap`
  ordering, compile-time counts, typed `Proc` mapping, and the reply-side
  repeat).

- `8c7f970` Phase 9 — typesafeai's typed answers and their validation.
  `Question`/`Answer` model the protocol's three shapes each and refuse an
  unmodeled tag; `Validation` accepts an answer only when it is the question's
  kind, its labels and legend match, its choice is the maximum, its score is on
  the probability-weighted mean, and its probabilities and confidence are inside
  `[0, 1]`, bounding the distribution's sum at `1e-3` exact or
  `min(size × 0.005, 0.02)` when stated in hundredths — never rescaled.
  Coverage: `spec/crig/providers/typesafeai/answers_spec.cr` (7 cells, red
  first), including `rejects_corrupt_answers` and
  `bounds_probability_rounding_tolerance`.

- `ecbe663` Phase 9 — typesafeai's Jev wire and configuration. `JevConfig` is
  the wire (upstream's `impl Wire for JevConfig`): a `Wire::Secret` credential,
  `jev-latest`, `POST https://api.typesafe.ai/v1/systemone` with the model
  flattened beside the request's `state`/`questions`, `x-typesafe-request-id`
  and the `/v1/systemone` route, refusing an empty credential or blank model;
  `from_env` reads `JEV_TOKEN` and refuses a blank one; the stored form redacts.
  `Request`/`Response` keep the protocol as JSON, `Operation::Evaluation` folds
  with `Stamped`, and the decoder is the shared `Wire::Json`. Coverage:
  `spec/crig/providers/typesafeai/wire_spec.cr` (6 cells, red first), including
  upstream's `recorded_mixed_batch`.

- `60592f3` Phase 9 — the four remaining provider deltas (Doubleword,
  HuggingFace, Mistral, Venice) turned out to be **identifiers only** upstream:
  their wires ride shared machinery that Phase 7 completed. Their public model
  tables are now pinned against the pinned tree by
  `spec/crig/providers/provider_delta_audit_spec.cr` (4 cells, ~50 identifiers
  plus Mistral's `256` batch cap and Venice's API root), so drift fails a spec.
  The audit found no gap; typesafeai is the phase's last piece.

- `a79e327` Phase 9 — VoyageAI's embedding wire. `VoyageAI::PROVIDER_NAME` and
  `VoyageAiConfig#embedding(model, ndims)` return `Wire::Embeddings` (`POST
  {base_url}/embeddings` with `{model, input}` plus only the options a caller
  set — `input_type`, `truncation` where `false` is a value, and
  `output_dimension` which also sets the reported width); the decoder emits
  vectors the fold pairs with the texts sent, with Voyage's single token count as
  input and total, and the reply's model reported. Coverage:
  `spec/crig/providers/voyageai/wire/embeddings_spec.cr` (6 cells, red first).

- `22badb2` Phase 9 — Cohere's image-embedding wire, which completes Cohere's
  wire surface. The port gained `Operation::ImageEmbedding` and
  `Embeddings::ImageEmbeddingResponse` (the fold names each input by its digest,
  so image bytes never travel back), `Embeddings.validate_image`/`image_data_url`
  (unsupported format or over 5 MB is a request failure before anything is
  sent), and `CohereConfig#image_embedding` → `Wire::ImageEmbeddings` with a
  one-image batch limit, the `1024` width, `input_type: "image"` and
  `embedding_types: ["float"]`. `Embedded`'s fold takes either embedding
  response, and the billed units now map like upstream's `to_usage`. Coverage:
  `spec/crig/providers/cohere/wire/image_embeddings_spec.cr` (6 cells, red
  first).

- `5a82cc8` Phase 9 — Cohere's text-embedding wire. `CohereConfig#embedding`
  returns `Wire::Embeddings` (`POST /v1/embed`, `search_document` by default,
  the `96`-document limit and the caller's-or-published width as metadata), and
  `EmbeddingsDecoder` pairs vectors by the operation's fold, preserves a
  200-with-an-error-envelope body through `ProviderError.from_provider_body`,
  and maps the reply's billed units and id onto the response. The wire reads its
  own reply shape because the recorded reply omits the legacy type's required
  `meta.warnings`. Coverage:
  `spec/crig/providers/cohere/wire/embeddings_spec.cr` (6 cells, red first);
  the image half is registered with what it needs.

- `5affbfc` Phase 9 — Cohere's chat stream decoder, so both modes fold alike.
  `ChatDecoder` folds `message-start` through `message-end` (text fragments into
  one part, tool calls assembled from their fragments through the shared
  pending-call writer, finish reason and usage), ignores the plan events, treats
  a malformed known event as corrupt and a stream without `message-end` as
  truncated; `Chat#encode` merges `"stream": true` into the same body and frames
  SSE. Coverage: `spec/crig/providers/cohere/wire/chat_spec.cr` (9 cells, red
  first), including the recorded unary/streamed parity pair.

- `b2f471d` Phase 9 — Cohere's chat wire, with its buffered reply folded.
  `CohereConfig#completion(model)` returns `Wire::Chat` (`POST /v2/chat`, the
  configuration's bearer credential, the ported request encoder so the wire and
  the legacy client emit the same body, no request-id header because Cohere
  documents none); `ChatDecoder` folds a buffered reply — text with citations,
  sealed reasoning, tool calls through the shared pending-call writer — with the
  legacy finish-reason normalization and the `tokens` billing block. A streamed
  request is refused at encode until the SSE half lands (registered). Coverage:
  `spec/crig/providers/cohere/wire/chat_spec.cr` (6 cells, red first, including
  the recorded request byte for byte and the reloaded-config sentinel leg that
  caught `Bearer [redacted]`).

- `c60ba00` Phase 9 — Anthropic's strict tools are the dialect's, and its model
  wire. `Messages#encode` asks for strict validation only when the caller
  requested it *and* `dialect.quirks.strict_tool_schemas` holds, so a gateway
  leaves rig-generated schemas untouched; `AnthropicConfig#models` returns the
  new `Wire::Models` (`GET {base_url}/v1/models`, `after_id` cursoring,
  percent-encoded, `classify_marker_keyed_frame(["data"])`, a cursor followed
  only when `has_more` names a non-empty one). That closes the Anthropic
  Messages surface. Coverage: a `messages_spec` cell contrasting Anthropic's
  sanitized strict schema with a `ZAI` gateway's untouched one, and
  `spec/crig/providers/anthropic/wire/models_spec.cr` (6 cells), red first.

- `d4aa3c6` Phase 9 — Anthropic's configuration builds its own wires, and the
  Messages options. `AnthropicConfig#completion(model)` and
  `#verify` are the factories; `Wire::Verify` now holds a configuration instead
  of a live client (upstream shape, descriptor from the dialect), with
  `Anthropic::Client#verify` going through `Client#config`; `Wire::Messages`
  gained `with_default_max_tokens`, `with_prompt_caching`,
  `with_automatic_caching`, `with_automatic_caching_1h` and
  `with_strict_tools`, each returning a copy. `with_static_prefix_cache_ttl` is
  registered as waiting on the encoder. Coverage:
  `spec/crig/providers/anthropic/config_spec.cr`, the messages options cells
  and the rebuilt `verify_spec.cr` — all red first.

- `dbebec0` Phase 9 — Anthropic's Messages SSE decoder, so both modes fold
  alike. `MessagesDecoder` folds `message_start` through `message_stop` (text
  with citations, thinking sealed by its `signature_delta`, tool calls buffered
  through the shared pending-call writer), ignores `ping`, raises the in-band
  error envelope, truncates a stream without `message_stop`, and classifies a
  malformed event as corrupt; `Messages#encode` frames SSE with
  `"stream": true` and upstream's `tool_choice` rule, retiring the refusal from
  `4ee7d5f`. Coverage: `spec/crig/providers/anthropic/wire/messages_spec.cr`
  (14 cells, red first), including the recorded buffered/streamed parity pair.

- `4ee7d5f` Phase 9 — Anthropic's Messages wire, with its buffered reply folded.
  `Wire::Messages` encodes `POST {base_url}/v1/messages` with the
  configuration's headers, a body whose `max_tokens` defaults from the dialect
  (and is refused when the model has no published limit), `Framing::Whole`, the
  dialect's request-id header and name; `MessagesDecoder` folds a buffered
  `message` into the turn (text with citations, thinking sealed by signature,
  provider-issued calls, usage, finish reason, ids, issuer). A streamed request
  is **refused at encode** until the SSE half lands (registered divergence).
  Coverage: `spec/crig/providers/anthropic/wire/messages_spec.cr` (8 cells, red
  first), including the recorded `text_turn_parity` body and the last
  `sends_no_sentinel` leg.

- `26baa7e` Phase 9 — Anthropic's Messages-format dialect vocabulary and
  `AnthropicConfig`. `Wire::MaxTokens` (per-model vs one fixed ceiling),
  `Wire::Quirks` (`anthropic`/`gateway`), `Wire::Dialect` (identity plus quirks,
  stored as its registered name, refusing unknown and modified ones) and the
  five registered dialects (`ANTHROPIC`, `ZAI`, `MINIMAX`, `MOONSHOT`,
  `XIAOMIMIMO`) with `all`/`by_name` and `normalize_base_url`;
  `AnthropicConfig` (credential as a `Wire::Secret`, API root, version, betas,
  dialect) with `from_env_with`, its own `headers` and a stored form whose
  dialect is its name; `Anthropic::Client#config`/`from_config`; and
  `Anthropic.default_max_tokens_for_model` (upstream's per-model limits).
  Coverage: `spec/crig/providers/anthropic/wire/dialect_table_spec.cr` (7 cells)
  and `spec/crig/providers/anthropic/config_spec.cr` (10 cells), both red first.

- `02eb92b` Phase 9 — Gemini's storable configuration and redaction leg.
  `Gemini::GeminiConfig` holds the credential as a `Wire::Secret` and the API
  root, serializes to upstream's exact stored shape, reloads with no credential,
  re-takes one with `with_api_key`, reads `GEMINI_API_KEY`, and builds the
  family's two URIs (`uri` with `?key=`, `interactions_uri` without);
  `Gemini::Client#config`/`from_config` make it the client's storable form.
  Coverage: `spec/crig/providers/gemini/config_spec.cr` (9 cells, red first).

- `7ae11ae` Phase 9 — Cohere's storable configuration and redaction leg.
  `Cohere::CohereConfig` (credential as a `Wire::Secret`, API root, `from_env`,
  `with_base_url`, `with_api_key`, `post_request`) plus
  `Cohere::Client#config`/`from_config`; upstream's
  `a_serialized_config_carries_no_key_material` and the Cohere leg of
  `a_reloaded_wire_sends_no_credential_sentinel`, restated on the legacy client.
  Coverage: `spec/crig/providers/cohere/config_spec.cr` (9 cells, red first).

- `5d2c05d` Phase 9 — Copilot's legacy client and builder hold the session
  token as a `Wire::Secret`, which **closes the credential sweep**: every v0.42
  client the port keeps now redacts its credential and pins the rendering.
  Coverage: `spec/crig/providers/copilot_credential_redaction_spec.cr` (4
  cells, red first, including a `proxy-ep` token that still resolves the
  endpoint as a secret).

- `aaa2c0e` Phase 9 — ChatGPT's client, ext and builder hold the token as a
  `Wire::Secret` (`access_token`/`secret` are the accessors; `config` still
  hands the credential to the wire), and `oauth_authenticate` replaces both the
  client's secret and its ext. Coverage:
  `spec/crig/providers/chatgpt_credential_redaction_spec.cr` (3 cells, red
  first).

- `f6682e2` Phase 9 — the credential sweep's seventh family: Z.AI. Both of its
  spellings hold the key as a `Wire::Secret` — the OpenAI-compatible
  `Client`/`ClientBuilder`, and the Anthropic-compatible builder, which now
  hands its inner `Anthropic::Client` an `AnthropicKey`. Coverage:
  `spec/crig/providers/zai_credential_redaction_spec.cr` (4 cells, red first).
  ChatGPT's `access_token` is the sweep's last family.

- `047af46` Phase 9 — the credential sweep's sixth family: Xiaomi MiMo. Both of
  its spellings hold the key as a `Wire::Secret` — the OpenAI-compatible
  `Client`/`ClientBuilder`, and the Anthropic-compatible builder, which now
  hands its inner `Anthropic::Client` an `AnthropicKey`. Coverage:
  `spec/crig/providers/xiaomimimo_credential_redaction_spec.cr` (4 cells, red
  first). Two families remain: `zai`, `chatgpt`.

- `07af723` Phase 9 — the credential sweep's fifth family: MiniMax. Both of its
  spellings hold the key as a `Wire::Secret` — the OpenAI-compatible
  `Client`/`ClientBuilder`, and the Anthropic-compatible builder, which now
  hands its inner `Anthropic::Client` an `AnthropicKey`. Coverage:
  `spec/crig/providers/minimax_credential_redaction_spec.cr` (4 cells, red
  first). Three families remain: `xiaomimimo`, `zai`, `chatgpt`.

- `8ad9d71` Phase 9 — the credential sweep's fourth family: Gemini.
  `GeminiExt`, `GeminiInteractionsExt` and `GeminiApiKey` hold the key as a
  `Wire::Secret` (`api_key`/`value` are the accessors the `?key=` query and
  `x-goog-api-key` read), and the clients now hand the secret to each other
  instead of the exposed value. Coverage:
  `spec/crig/providers/gemini/credential_redaction_spec.cr` (5 cells, red
  first); the encoded request's rendering was already the verify wire's cell.
  Four families remain: `minimax`, `xiaomimimo`, `zai`, `chatgpt`.

- `0ec7f1a` Phase 9 — the credential sweep's third family: DeepSeek.
  `DeepSeek::Client` holds its key as a `Wire::Secret` (`api_key` is the one
  accessor; `default_headers` and the model lister's header call it) and its
  builder holds a `Wire::Secret?`, so neither states the token while the bearer
  header still reaches the request. Coverage:
  `spec/crig/providers/deepseek_credential_redaction_spec.cr` (3 cells, red
  first). Five families remain: `gemini`, `minimax`, `xiaomimimo`, `zai`,
  `chatgpt`.

- `2cbb637` Phase 9 — the credential sweep's second family: Cohere.
  `Cohere::Client` holds its key as a `Wire::Secret` (`api_key` is the one
  accessor and only `default_headers` calls it) and `Cohere::ClientBuilder`
  holds a `Wire::Secret?`, so neither the builder nor the client states the
  token while the bearer header still reaches the request. Coverage:
  `spec/crig/providers/cohere/credential_redaction_spec.cr` (3 cells, red
  first). Six families remain: `deepseek`, `gemini`, `minimax`, `xiaomimimo`,
  `zai`, `chatgpt`.

- `6b106b9` Phase 9 — the credential sweep's first family: Azure.
  `AzureOpenAIAuth` holds its api-key or Entra token as a `Wire::Secret`
  (`value` is the one accessor and only `headers` calls it), and
  `AzureOpenAIClientParams#api_key` is one too, so neither the credential, the
  parameters, the builder nor the client states the token while the `api-key`
  header and the Entra bearer still reach the request. Coverage:
  `spec/crig/providers/azure_credential_redaction_spec.cr` (5 cells, red first).
  Seven families remained: `cohere`, `deepseek`, `gemini`, `minimax`,
  `xiaomimimo`, `zai`, `chatgpt`.

- `c1e96be` Phase 9 — the credential sweep starts with the shared
  `Crig::BearerAuth`: it holds a `Wire::Secret`, so every client built from it
  (`openai`, `groq`, `mira`, `hyperbolic`, `moonshot`, `mistral`,
  `huggingface`, `voyageai`, `openrouter`, `xai`, `deepseek`, …) stops
  rendering its token, while `token` and `into_header` still hand it to the
  request. Coverage: `spec/crig/dyn_client_builder_spec.cr`'s two `BearerAuth`
  cells. The plan records the sweep's shape and the eight families still to
  convert.

- `9b1e89a` Phase 9 — Gemini reports upstream's `gcp.gemini` name. The constant
  (`PROVIDER_NAME`) is now the one label, and the reasoning `ISSUER` derives
  from it as upstream's `Issuer::from_static(PROVIDER_NAME)` does; every site
  that states a name names it — a completion response's `provider`, the
  interactions span and response, the internal completion helper, and the
  credential check's descriptor. The item's embedding/cached-content/
  interactions descriptors do not exist yet (those surfaces are legacy
  clients), so the item records them as waiting on their wires. Coverage: new
  `spec/crig/providers/gemini/provider_name_spec.cr` and the label assertions
  in `gemini/{main,reasoning_issuer,verify}_spec.cr`, which now read the
  constant.

- `2f94ec8` Phase 9 — VoyageAI's rerank wire (upstream
  `providers/voyageai/wire.rs`), the last wire the phase's deferred list owed.
  `VoyageAI::VoyageAiConfig` holds the credential as a `Wire::Secret` and the
  API root and serializes (so a host may store it);
  `VoyageAI::Wire::Rerank` posts the query, the documents, the model and the
  options the caller set (an unset option is absent — `false` is a value) and
  declares the 1000-document batch limit; `VoyageAI::Wire::RerankDecoder`
  reads a ranking or the error envelope Voyage answers a 200 with, which is
  raised as the preserved body. The legacy `RerankModel#rerank` keeps its
  surface but drives the wire, and **`RerankError` is retired** — a failed
  rerank is the unified `ProviderError`. `Driver::Model`'s unary path now
  enriches a decode failure with the reply's status, request id and headers
  (upstream `driver.rs`'s `enrich`), which is what lets a 200 error envelope
  report its status. Coverage: new
  `spec/crig/providers/voyageai/wire/rerank_spec.cr` (7 cells) plus the
  converted `voyageai_rerank_spec.cr`; inventory lists the config, wire,
  decoder, reply and the six upstream cells.

- `60f1fcf` Phase 9 — Gemini's credential check (upstream
  `gemini/model_listing.rs::VerifyKey`), which also unifies the corrupt-frame
  failure. `Gemini::Wire::VerifyKey` `GET`s `{base_url}/v1beta/models` with the
  `?key=` query the provider's other routes carry, framed `Whole` with an empty
  body; its decoder is upstream's `VerifyKeyDecoder` — a page carrying
  `models`/`nextPageToken` must decode (a non-list `models` is corrupt), any
  other valid body is skipped, and a success verifies with no body at all.
  `Gemini::Client#verify` drives it through `Driver::Model` + `HttpTransport`.
  Two vendor-fidelity fixes fell out: `Driver.triage` now raises
  `ProviderError.json` for a corrupt frame (upstream
  `Err(ProviderError::from(serde error))`) instead of the bare
  `JSON::ParseException`, and `Internal::Wire.decode_known` classifies a typed
  deserialization failure (`JSON::SerializableError`) as corrupt rather than
  letting it escape. Coverage: new
  `spec/crig/providers/gemini/verify_spec.cr` (8 cells, including the
  rendering that keeps method and path and never states the query credential)
  and `spec/crig/driver/driver_spec.cr`'s two corrupt-frame cells. Registered:
  upstream names Gemini `gcp.gemini`, the port says `gemini` in its
  descriptors, issuer and a response's `provider` — one atomic item recorded in
  Phase 9. Inventory: Gemini's `Client.verify` moved to `ported`, with rows for
  `VerifyKey`, `VerifyKeyDecoder` and `MODEL_PAGE_MARKERS`.

- `b25d96e` — two fidelity corrections to the landed redaction/report work:
  `MemoryError` states its kind as upstream's `#[error(...)]` does
  (`"Memory backend error: …"`, `"Memory policy error: …"`,
  `"Memory internal error: …"`), and `Anthropic::Client` splits its headers as
  upstream's `AnthropicConfig::headers` does, so the verify check sends exactly
  the credential, the version and the betas.

- `905ecab` Phase 9 — Anthropic's credential check (upstream
  `providers/anthropic/wire.rs::Verify`, `client/verify.rs`).
  `Anthropic::Wire::Verify` holds the client and `GET`s `{base_url}/v1/models`
  with `x-api-key`, `anthropic-version` and the betas — the Messages API's own
  model list, so the check spends no tokens — framed `Whole` with an empty body
  over `Crig::Operation::Verify` + `VerifyDecoder`. `Anthropic::Client#verify`
  drives it through `Driver::Model` + `HttpTransport` and lets `#verify` apply
  the verdict, so a 401/403 is `ProviderError`'s `InvalidAuthentication`
  (reply kept, never retried) and any other failure keeps its reply and retry
  verdict; the client includes `Crig::Client::VerifyClient`.
  `AnthropicKey` now holds its token as a `Wire::Secret`, closing a real leak —
  `Client#inspect` used to print `@token="sk-ant-…"` — while `token` still
  feeds the `x-api-key` header. Coverage: new
  `spec/crig/providers/anthropic/verify_spec.cr` (the check's method, path and
  three headers, the 401/403 verdict over a real reply, a 529 keeping its reply
  and `Retry-After` verdict, the encoded rendering keeping method and path and
  never the key, the client's rendering, and the `VerifyClient` contract).
  Inventory: `Client.verify` moves to `ported` and the wire gets its row.
  `make format`, `make lint`, `make test` (3017 examples) green.

- `0dc6a68` Phase 4 — credential and diagnostic redaction (#2546). A resolved token no
  longer renders anywhere: `ChatGPT::OAuth::AuthContext` and
  `Copilot::OAuth::AuthContext` hold their token as a `Wire::Secret`, so every
  rendering of the context — and of the field itself — is `[redacted]` while
  `expose` still hands the token to the client that stores it (one call site
  each). The rest of the value's contract was already in place and is now
  pinned as the item's coverage: `Wire::Secret` renders and serializes only the
  sentinel and reloads it as no credential, `Wire::Body` prints its shape and
  size, `Wire::Encoded` keeps the method and path and drops scheme, authority,
  query, headers and body, and the OpenAI family's config/wire round-trip
  property is asserted on both completion endpoints. Coverage: new
  `spec/crig/providers/oauth_context_redaction_spec.cr` (the two auth-context
  cells of `wire/secret/tests.rs`), plus `spec/crig/wire/secret_spec.cr`,
  `spec/crig/wire/encoded_spec.cr` and
  `spec/crig/providers/openai/config_spec.cr`. The Anthropic, Cohere and Gemini
  legs (their config round-trips and Gemini's `?key=` encoded-debug cell) are
  registered with Phase 9's wires. `make format`, `make lint`, `make test`
  (3011 examples) green.

- `fc0674c` Phase 4 — the `error/tests.rs` taxonomy ledger is closed. Every cell of that
  file now has a ported counterpart or is registered at the phase that owns its
  column, and the ledger is written out in the plan. Two cells were the gaps:
  `wrapped_memory_error_retains_nested_sources` needed what upstream's
  `Backend(Box<dyn Error>)` carries, so `MemoryError.backend(error)` now wraps
  its cause (upstream's `"Memory backend error: <display>"`) and the report's source chain
  reaches the nested error; and the
  `reports_match_the_replaced_error_enums` goldens were missing their
  `HttpError(Instance)` row (message, retry verdict). Registered elsewhere:
  the goldens' `boundary` column and
  `response_shaped_faults_report_the_decode_boundary` are Phase 6's
  `ProviderError#boundary`, and the four `vector_*`/`retrieval_wrapping_*`
  cells are Phase 10's `ErrorReport.from(VectorStoreError)` — both lists name
  them. Coverage: `spec/crig/memory_spec.cr` and
  `spec/crig/provider_error_spec.cr`. `make format`, `make lint`, `make test`
  (3009 examples) green.

- `12aa329` Phase 4 — the tool and memory reports: a tool failure is now an
  `ErrorReport`. `ToolExecutionError#report` builds `ErrorKind::Tool` carrying
  the tool's own classification, its retry verdict, the message and the tool's
  code/http status/refusal; `#is_retryable?` answers the explicit override first
  and the kind's default second, so `retryable`, `is_retryable?` and the report
  agree for all nine kinds. Because a Crystal enum holds no data, the payload
  travels beside the kind on `ErrorReport#tool_kind` and the report's JSON —
  now hand-written so the field can take two shapes — states it as upstream's
  externally tagged enum does (`{"kind":{"tool":"timeout"}}`), refusing a pair
  that disagrees in either direction. `ErrorKind` gained `Tool`,
  `MemoryBackend` and `MemoryPolicy`; `MemoryError#report` maps its three kinds
  and is never retryable; `ErrorReport.source_chain` is the one chain helper the
  provider, tool and memory reports share. `ToolErrorKind` moved to
  `src/crig/tool/error_kind.cr` — one table for name, default retryability and
  default feedback — and `ToolExecutionError.new` now starts its verdict at the
  kind's default, as upstream's constructor does. Coverage: new
  `spec/crig/tool/error_report_spec.cr` (the three ported cells, the wire form
  and its round-trip, and the invariant), the `memory_error_kinds` cell in
  `spec/crig/memory_spec.cr`, and the kind-code cell in
  `spec/crig/provider_error_spec.cr`. `make format`, `make lint`, `make test`
  (3008 examples) green.

- `8295e5b` Phase 4 — the credential check reaches the client surface: `OpenAI::Client`
  gains `#config` (the OPENAI dialect, its credential, base URL and
  instruction placement) and `#verify`, which builds the dialect's verify wire
  and drives it through `Driver::Model` + `HttpTransport`, so the check is the
  dialect's `GET` with the bearer credential, a 401 or 403 is
  `ProviderError`'s `InvalidAuthentication` verdict (reply kept, never
  retried), and every other failure keeps its reply and retry verdict. The
  client includes `Crig::Client::VerifyClient`, giving that contract its first
  production implementor. The `Client::VerifyError` stand-in is **deleted**
  (upstream replaced the enum with `ProviderError`; `error/tests.rs` names the
  replacement), and the four cells that exercised it moved onto `ProviderError`.
  Coverage: new `spec/crig/providers/openai/client_verify_spec.cr` (5 cells: the
  check path and credential, the 401/403 verdict over a real reply, a 503
  keeping its reply and `Retry-After` verdict, the configuration the wire is
  built from, and the interface), the client-interface double, and the
  funnel/helper specs. Inventory: the v0.42 `VerifyError` rows are dropped and
  the three client `verify` methods are listed (OpenAI ported; Anthropic and
  Gemini `not started`, Phase 9). `make format`, `make lint`, `make test`
  (3002 examples) green.

Earlier work (and the per-item detail behind it) is in `git log --oneline`
and the checkbox list in [`plans/v43.md`](./v43.md); each commit message names
the upstream revision and the gate result.
### Provider-switch procedure (reference)

All twelve provider switches landed this way (Groq, Perplexity, Hyperbolic,
Doubleword, Azure, Moonshot, MiniMax, Z.AI, Xiaomi MiMo, Together, Copilot's
Chat half, and Hugging Face). The provider-model half of Phase 7 is complete,
so this is a reference for the next vendor that lands on the wire rather than
a work item.

1. Read `vendor/rig/crates/rig-core/src/providers/<name>.rs` and its dialect
   in `providers/openai/wire/dialects.rs`; note the dialect name (the wire's
   `provider:`), the base URL(s), the auth, and every non-baseline quirk.
   `openai_vendor!(<DIALECT>, …)` means "one model on the Chat wire".
2. Write `spec/crig/providers/<name>_wire_model_spec.cr` **before** touching
   `src/`: a `FakeOpenAIChatServer` bound to `127.0.0.1:0` (it records
   `requests` and, since the Xiaomi switch, `headers`), with the client
   pointed at the dialect's real base shape (bare host for Together/Copilot,
   `<host>/v1` elsewhere; `http://127.0.0.1:1` for a cell that must send
   nothing). Cells: shared body + the dialect's own rule (steering, refusal,
   no `response_format`, …), no `stream` key unary, provider name and
   `raw_response`, issuer-scoped reasoning replay, streamed terminal record +
   message id, plus any client-surface gap the dialect names
   (`base_url_env`, auth header).
3. Run it: expect red where the legacy path genuinely differs. Cells that
   already pass are still worth keeping — they are the characterization that
   must survive the swap. If a cell's *expectation* is wrong, check
   `vendor/rig` before "fixing" the code (a mixed `additional_params.tools`
   array, for instance, replaces the typed tools in upstream too).
4. Switch `completion`/`stream` onto `ChatWire` + `Driver::Model` +
   `HttpTransport`, with the span via `Completion::WireResponseMetadata` and
   the stream via `WireChoices`; delete the typed request class, its
   `ToolChoice` twin, the SSE parser/`StreamingProfile` and any client method
   that only they used (keep whatever the embedding/modality paths still
   call).
5. Retarget the provider's remaining spec cells: either encode through
   `ChatWire` directly (`spec/crig/providers/<name>_main_spec.cr` pattern) or
   move them into the new wire spec; delete cells whose rule now lives on the
   wire and is characterized in
   `spec/crig/providers/openai/wire/chat_*_spec.cr`. Never leave a cell that
   pins an old message upstream no longer uses.
6. Gates, in order: `crystal tool format --check src spec`,
   `ameba src spec`, `crystal spec` (all green; `ameba` ~10 min, `spec`
   ~6–8 min). Then update `plans/parity.md` (Last landed entry, Next up,
   plan-file row, Phase 7 row, the gate-baseline example count, this
   procedure if it changed), `plans/v43.md` (`[x]` bullet + **Next here**),
   `plans/parity/v43-active.md` (`[x]` line + remaining list), and
   `plans/inventory/rust_port_inventory.tsv` (dialect const → "chat half
   complete", plus `CompletionModel.completion`/`.stream`/`type` rows).
7. One atomic `port: <Provider> on the v0.43 wire (#2538)` commit naming the
   divergences (auth header, earlier refusal, dropped message) with the gate
   results and the upstream revision. Stage explicit paths — never
   `shard.lock`.

### Trajectory

v0.44.0's stack is cumulative: Phases 1–6 (`TYPED_OPTIONS`' `P1…P6` — make
room, `GenerationOptions`, the model catalog, typed provider options/extras, one
`raw` shape, citations and cost) are the substrate every provider wire encodes
against, so they block everything else. Phases 7–14 are the stream/history
surfaces and the provider rewiring, which largely do not block each other. Phase
15 is the non-core scope decision and Phase 16 is the corpus, reconciliation and
release gate. (The v0.43 trajectory — phases 1–7 the shared layer, 8–11 provider
follow-ups, 12–13 decisions and release — is closed and lives in
[`plans/parity/v43-active.md`](./parity/v43-active.md).)

## Session continuity

`plans/parity.md` (this file) is the single source of truth for where we are;
do not re-derive state from git history. At the start of every session:

1. Read [Pick up here](#pick-up-here-next-session) first: it names the next
   feature and the slice to start with, the files and seams that already exist,
   the cells to port first, and the small known gaps found but not yet fixed.
   Then skim **Next up**, **Last landed** and the **Crystal porting gotchas**.
   Open [`plans/v44.md`](./v44.md) for that item: its first unchecked leaf is not
   necessarily next (the plan's ordering is the queue). The generated
   inventory's `missing` rows lag the code — verify a candidate against `spec/`
   before trusting it.
2. Skim `git log --oneline -10` and `git status`. The last commit should be the
   previous feature (`port: ...`), committed atomically; `git status` should be
   clean apart from an unrelated pre-existing `shard.lock` update. Finish or
   stash anything else before starting.
3. Confirm a clean baseline: `crystal tool format --check src spec`,
   `ameba src spec`, `crystal spec` (all green).
4. Pick the next feature, port the upstream test(s) first (red → green), then
   satisfy the repository workflow in `AGENTS.md` and the rule below.
5. After the feature, refresh the **Where we are** block (current focus + next
   up) and the phase list, update the curated inventory if touched, and commit.

**Definition of done for every feature** (from `AGENTS.md`): upstream behavior
preserved; upstream tests (or characterization specs) added and passing; gates
green; parity docs/inventory updated; any intentional divergence documented.
Commit as one atomic commit whose body names the feature, the changed files,
the upstream reference (`upstream #NNNN`), and the gate results, so a new
session can resume from the commit alone.

**Deferring work to a later phase is not done until that phase owes it.** When a
feature lands with a behavior postponed to a later phase (a span from Phase 6, a
unified error from Phase 4, a packaging decision from Phase 12), the same commit
must add the work item to that phase's **Deferred into this phase** list in
`plans/v44.md`, naming the upstream reference, the source file that stands in
for it today, and the spec that will have to stay green. A comment at the source
is not enough on its own: the source is read while working on the feature, so it
is exactly the place a later session will not look.

**This file is already split.** The detailed phase lists live in
`plans/parity/<area>.md` and are linked from
[Plan files](#plan-files-status-and-what-is-being-worked-on), which also marks
each file complete/in-progress and names the file being worked on plus the next
one to start. Keep this file to the **Where we are** block (last landed, current
focus, next up, gotchas, gate baseline, phase status, plan-file index), session
continuity, and the baseline; when a section outgrows that, split it the same
way and update the index in the same commit.

## Upstream Baseline

- **Repository**: `https://github.com/0xPlaygrounds/rig.git`
- **Crates**: `crates/rig-core` (v0.44.0 also churns `rig-agent`, `rig-cassette`, `rig-ecs` and the satellites tracked in Phase 15)
- **Pinned upstream**: `2d1071e0e0c602f994e9d6cfd8cf5faea6f53650` (rig-core v0.44.0, tagged 2026-10-07); previous baseline `654567eb64274fca00cab86cdd32c86b9913769e` (v0.43.0)
- **Crystal release target**: `v0.44.0` (in progress); `0.43.0` is released and reconciled (the v0.43 ledger closed at 3,880 ported / 0 missing / 0 partial / 202 intentional divergences at the time of the pin).

## Remaining Gaps

- The curated ledger — `plans/inventory/rust_port_inventory.tsv`, **4,066 rows**
  against the pinned v0.44.0 tree — is the source of truth for each symbol's
  state. Its header says `# baseline=v0.44.0 (2d1071e0…)` and its rows are 3,172
  `ported`, 170 `intentional_divergence` and **724 `missing`**; each missing row
  names the phase that owns it, and the marker ceiling in
  `spec/crig/ledger_triage_spec.cr` records the bucket. The two generated
  manifests beside it (`rust_source_parity.tsv`, 2,688 items;
  `rust_test_parity.tsv`, 1,378 tests) are inputs it reconciles, not a second
  opinion: when they disagree, the curated row and its `crystal_refs` win.
- The v0.43.0 baseline is fully reconciled and must not be re-drained. The v0.44
  work is the five new subsystems (`TYPED_OPTIONS` `P1…P6`), the provider
  rewiring that consumes them, and the drain of the 827 registered rows (most
  are discovery renames awaiting a re-point, not new behavior).
- Upstream `rig-core`'s test suite has not been re-run side by side with
  `crystal spec` since the pin (the adversarial harness exists:
  `./scripts/verify_parity_adversarial.sh . vendor/rig/crates/rig-core rust 'crystal spec' 'cargo test -p rig-core'`),
  and it must be run against v0.44.0 before the release gate.
- Phase 16's corpus adoption and the release gate are the closing phase's own
  remaining items.

## Companion Crates Ported

| Crate | Status | Crystal Location |
|-------|--------|-----------------|
| `rig-memory` | ✅ Complete | `src/crig/memory.cr`, `src/crig/memory/policies.cr` |
| `rig-vectorize` | ✅ Complete | `src/crig/vector_store/vectorize.cr` |
| Others | ⬜ (separate repos) | — |

