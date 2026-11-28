# Roadmap context before the split

**Status: archived snapshot (2026-11-28).** Historical figures and next steps
are preserved as recorded; resume only from [the live roadmap](../../parity.md).

# crig Parity Roadmap

> **Start here.** New session? Read the [Where we are](../../parity.md#where-we-are) block
> below for the current focus and the next feature, then confirm the working
> tree and a clean baseline (see [Session continuity](../../parity.md#session-continuity)).

The detailed, feature-sized checklist is [plans/v44.md](../../v44.md) — the live
phase. This file records where the work stands, is the first thing a session
reads, and indexes the per-area plan files (see
[Plan files](../../parity.md#plan-files-status-and-what-is-being-worked-on) below); the v0.44
and v0.43 phase roll-ups and the closed release plans live in `plans/parity/`.
Per-symbol state lives in `plans/inventory/`, not here.

Status legend: `complete`, `in progress`, `not started`.

## Where we are

**Resuming with a small context window?** Read this section top to bottom: the
plan-files row says which phase is live, [Pick up here](../../parity.md#pick-up-here-next-session)
names the next feature and its files, then run the four commands under
[Gate baseline](../../parity.md#gate-baseline). That is enough to pick up;
[plans/v44.md](../../v44.md) has the per-item checkbox detail and `plans/inventory/`
has per-symbol state (its `missing` rows lag the code — verify against `spec/`
before trusting one).

**The pin moved to v0.44.0 on 2026-11-23 and the ledger is re-based onto it.**
`vendor/rig` is at `2d1071e0e0c602f994e9d6cfd8cf5faea6f53650` (`v0.44.0`, tagged
2026-10-07); [plans/v44.md](../../v44.md) opened with the 369-row path delta and the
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
[Pick up here](../../parity.md#pick-up-here-next-session). **Ollama split mapping landed in slice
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
[`plans/parity/v43-active.md`](../v43-active.md); do not re-open its
phases.

### Plan files (status, and what is being worked on)

| File | Area | Status |
| --- | --- | --- |
| [`plans/v44.md`](../../v44.md) | **v0.44.0 checklist — the live plan** | **in progress** — Phases 0–5 complete with their explicit deferrals registered; **Phase 6 is live**, native lifecycle and shared history adaptation landed; completion preparation/fold-owned provenance implemented; Azure Chat replay adoption next. Phase 5 closed in slice 18 after 58 rows were audited (the original 57 plus one Copilot registration): 2 ports, 20 gaps owned by Phase 6 and 36 by Phase 7. |
| [`plans/parity/v44-active.md`](../v44-active.md) | v0.44.0 phase status + exit conditions | **in progress** — Phases 0–5 complete; **Phase 6 live** (shared history adapter landed; completion preparation/fold-owned provenance implemented; Azure Chat replay adoption next); Phases 7–16 not started |
| [`plans/v44_phase_0_triage.md`](../../v44_phase_0_triage.md) | v0.44.0 delta triage detail (Phase 0) | **in progress** — path delta, drift report and re-base recorded; deletion triage open |
| [`plans/v43.md`](../../v43.md) | v0.43.0 checklist, per item | **complete — Phase 13 closed it on 2026-11-21**, and `0.43.0` is released. Its ledger closed at 3,880 `ported` / 0 `missing` / 0 `partial` / 202 divergences, and the four gates plus `scripts/verify_parity_adversarial.sh` were green against `rig-core` v0.43.0. Do not re-open any landed phase's work. |
| [`plans/parity/v43-active.md`](../v43-active.md) | v0.43.0 phase status roll-up + exit conditions | complete (every phase it rolls up has landed) |
| [`plans/parity/v42-historical.md`](../v42-historical.md) | v0.42.0 plan, all phases | complete — closed, do not restart |
| [`plans/parity/v41-and-earlier.md`](../v41-and-earlier.md) | v0.41.0 – v0.39.0 plans | complete — closed |
| [`plans/v43_phase_0_triage.md`](../../v43_phase_0_triage.md) | v0.43.0 delta triage detail (Phase 0) | complete |

Only one phase is live at a time. Resume from **Pick up here** below, take the
item it names in `plans/v44.md`, and refresh this file's **Where we are** block
plus the `plans/parity/v44-active.md` phase row when the item or phase lands.
