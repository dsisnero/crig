# v0.43 closure snapshot

**Status: archived snapshot (2026-11-28).** Historical figures and next steps
are preserved as recorded; resume only from [the live roadmap](../../parity.md).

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
live in [plans/next-target.md](../../next-target.md), which starts the next re-base.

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
   rows) with the dialect hooks (3 rows). See [Pick up here](../../parity.md#pick-up-here-next-session).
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
[Gate baseline](../../parity.md#gate-baseline)). If `crystal spec <one file>` aborts with
`BUG: ... has no type`, that is the toolchain bug in the porting notes, not a red
test: run the whole suite instead — `spec/crig/streaming/relayed_spec.cr` alone
still trips it.
