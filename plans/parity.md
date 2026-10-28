# crig Parity Roadmap

> **Start here.** New session? Read the [Where we are](#where-we-are) block
> below for the current focus and the next feature, then confirm the working
> tree and a clean baseline (see [Session continuity](#session-continuity)).

The detailed, feature-sized checklist is [plans/v43.md](./v43.md). This file
mirrors it at a high level and records where the work stands. Per-symbol state
lives in `plans/inventory/`, not here.

Status legend: `complete`, `in progress`, `not started`.

## Where we are

**Resuming with a small context window?** Read this section top to bottom, then
run the three commands under [Gate baseline](#gate-baseline). That is enough to
pick up; [plans/v43.md](./v43.md) has the per-item checkbox detail and
`plans/inventory/` has per-symbol state (its `missing` rows lag the code — verify
against `spec/` before trusting one).

### Last landed (newest first; full history in `git log --oneline`)

- Phase 7 — streamed invalid-tool recovery (upstream #2447): a streamed call
  that closes with non-JSON arguments now reaches the same
  fail/retry/repair/skip recovery an unknown name does.
  `AgentRun#streamed_invalid_tool_call_context`/`#resolve_streamed_invalid_tool_call`
  (in `run/streamed_recovery.cr`) build the diagnostics and apply the policy
  with partial-turn rollback (malformed arguments fail closed with the
  malformed-input report and cannot be repaired; retry consumes the shared
  budget; skip feeds the parse failure back without the raw bytes);
  `PartialStreamedTurn#assistant_message`/`#rollback_messages`,
  `StreamedTurnAssembler#partial_turn`/`#resolve_pending_invalid`, and the
  `EmitToolCall` event make the resolution observable, and a streamed attempt
  now resets its per-turn completion-call guard when the next request is
  prepared. Coverage: `spec/crig/agent/streamed_invalid_recovery_spec.cr`. The
  streamed driver that consumes the provider's typed error (and
  `StreamedResolution::Ignored`) is what remains.
- `377439f` Phase 7 — Chat stream reasoning details: `OpenAI::Wire::Chat::
  ReasoningDetail` (`reasoning.text`/`summary`/`encrypted`), the raw
  `reasoning_details` on the streamed delta, encrypted blocks written before
  text, and signatures that close their part or stand alone. All 11 upstream
  `hard_case_tests.rs` cells are now ported.
- `1e006d0` Phase 1/7 — OpenAI Chat stream decoder over the v0.43 wire:
  `Providers::Internal::Thoughts` and `Providers::OpenAI::Wire::Chat`
  (`ChatFrame`/`ChatChoice`/`ChatEvent`/`Quirks`/`StreamDecoder`). Chunks now
  write through the v0.43 writer: reasoning, text, buffered tool calls, and
  the terminal finish/usage/ids; 9 upstream hard-case cells plus a
  native-finish-reason cell. `reasoning_details` signatures, the unary body,
  the terminal `raw`, and the production Chat `encode` remain.
- `5c0edf7` Phase 2 — relayed completion stream: `Relayed`
  (item/done), `Streamed#into_relay`, `RelayedStream.relay`, `Turn.relayed`;
  the reading split into the `Streamed` base + `WireStreamed`, so a stream can
  come from a wire's frames or from another fold's items. Relay errors raise
  (upstream yields them as items) and the relay is its own class (Crystal's
  stream carries wire types) — documented divergences.
- `d068144` Phase 2 — buffered pending-call writer: `Turn` now buffers the
  tool call a wire streams under an index until its id and name are known
  (`call_fragment`/`announce_pending`/`decorate_pending(_at)`/`pending_*`/
  `close_pending`/`drop_pending`), with `CallFragment`, `Pending`,
  `Arguments` (moved out of `Turn`), and `DuplicateCallId`; a late id/name
  opens the call, an id-less wire gets a rig-issued id, a reused index
  delivers the call it held, and the dual-wire item id plus the
  provider-issued flag now survive onto the replayed call.
- `d3a48d7` Phase 2 — completion operation fold + writer: `Operation::Completion`,
  `Finish`, `Turn` (text/reasoning/call drafts, `Seal`, `IfMalformed`,
  `MalformedToolInput`), `Out` completion writer pass-throughs, and
  `Streamed#partial`/`message_id`/`reasoning_issuer`; a frame that ends a reply
  now drains its last items.
- `9718434` Phase 5 — relay-front reasoning issuers: `Chat::OpenAIRequestParams`
  carries a per-dialect `gateway` + `upstream_reasoning_issuer` flag and derives
  its issuers from `Wire.replay_reasoning_issuers`, so
  `from_openai_request_params` scopes `replayable_to` and `from_core_message`
  filters reasoning per issuer; Azure/Groq/Hyperbolic/Doubleword/Moonshot/
  Minimax/Z.AI/Xiaomi MiMo/Copilot/Perplexity/Together name their own gateway,
  and DeepSeek gained `DeepSeek::ISSUER` with decode sealing + encode filtering.
- `a5dc2ed` Phase 5 — OpenRouter request-side reasoning replay:
  `CompletionModel.build_request` derives
  `OpenAI::Wire.replay_reasoning_issuers("openrouter", model, true)`, runs
  `replayable_to`, and passes those issuers to `Message.from_core_message`.
- `e458027` Phase 5 — OpenRouter decode seals relayed reasoning to
  `upstream_reasoning_issuer("openrouter", model)` (Claude → `anthropic`, else
  `openrouter/<vendor>`).
- `1ecb0a4` Phase 7 — Responses input reasoning item carries `reasoning_text`
  `content` plus the last `signature` (`OpenAIReasoning`).
- `a995521` Phase 5 — OpenAI Chat: `OpenAI::ISSUER`, decode seals
  `reasoning_content`, encode filters via `replayable_to`; each relaying
  dialect now names its own gateway.
- `1d26fd4`, `4eaa077`, `dba74d1`, `98aa2b6` Phase 5 — Cohere, Ollama, Gemini,
  Anthropic sealed-reasoning wiring (decode seals to `<provider>`; encode
  `replayable_to` + per-part drop).
- `404f3ee` Phase 5 — sealed-reasoning message wiring + replay scope
  (`AssistantContent#reasoning_issuer`, `Message#replays_to`,
  `CompletionRequest#replayable_to`).
- `76f7e05` Phase 7 — `Providers::Internal::WireIds` request-local tool-id
  spelling.
- `14b906b`, `0f40ad9`, `08ec753`, `7cb9679`, `49e63b6`, `50d4d07` Phase 2 —
  request validation; streaming `Streamed`/`Model#stream`; transport vocabulary
  (`Opened`/`Opening`/`Transport`) + unary `Model`; `Wire` contract + frame-fed
  `Driver`; reply-decode core + `Json`; wire data-model vocabulary.

### Current focus

- **Phase 2 is functionally complete for the shared layer and now has the
  completion operation and its full writer.** Landed: wire data vocabulary
  (`Mode`/`Flow`/`Reply`/`Capabilities`/`Descriptor`/`Call` +
  `ProviderCapabilities`/`GenAiOperation`), `Operation`/`Fold`/`Whole`/
  `Shared`/`Out`/`Decoder`/`Json`, the `Wire` contract + frame-fed `Driver`,
  `Exchange`/`Opened`/`Opening`/`Transport`, `Driver::Model` (`call` + `stream`
  with `Streaming::Streamed`), `Operation#validate`/`Wire::RequestError`, and
  `Operation::Completion` (`Finish`, `Turn`, `Seal`, `IfMalformed`,
  `MalformedToolInput`, the buffered pending-call family, `CallFragment`,
  `Pending`, `DuplicateCallId`) with `Streamed#partial`/`message_id`/
  `reasoning_issuer`, and the relayed completion stream (`Relayed`,
  `Streamed#into_relay`, `RelayedStream.relay`). The completion writer is now
  complete; the `Encoded` observation projector hooks move with Phase 6
  because they need the observe adapter's `ObservationSink`.
- **Phase 5 provider wiring is done** for Anthropic, Gemini, Ollama, Cohere,
  OpenAI Chat, OpenRouter, and the relay fronts (DeepSeek, Moonshot, Azure,
  Groq, Hyperbolic, Doubleword, Minimax, Z.AI, Xiaomi MiMo, Copilot,
  Perplexity, Together) — decode attribution + request-side replay. Reasoning
  is a value plus `reasoning_issuer` (not a Rust `Sealed<T>`); unsealed
  reasoning (issuer nil) never replays.
- **Phase 7** gained `WireIds`, the Responses input reasoning item, the OpenAI
  Chat stream decoder on the v0.43 wire (the first provider decoder wired to
  the writer), and the run-level streamed invalid-tool recovery (upstream
  #2447) — a mid-stream call with non-JSON arguments now carries a typed
  `MalformedArguments` reason and resolves through fail/retry/repair/skip with
  partial-turn rollback. Many OpenAI Chat unary cells are already ported.

### Next up (ordered candidates)

1. **Phase 7 — the streamed engine then consumes the typed malformed-input
   error.** The assembler seam and the run's recovery are ported; what remains
   is the driver: feed `Operation::MalformedToolInput`/`Wire` stream errors into
   `StreamedTurnAssembler#surface_malformed_input`, call
   `AgentRun#resolve_streamed_invalid_tool_call`, apply the
   `StreamedResolution` back to the assembler, and route `Ignored` (needs an
   empty assembled turn). Today `AgentRunner` drives unary completions, so the
   runner-level end-to-end cells of `malformed_tool_args_tests.rs` cannot be
   ported yet.
2. **Phase 7 — the rest of the OpenAI Chat wire.** The unary
   `chat.completion` body, the terminal `raw` record, and the production Chat
   wire `encode`, which also lets the real provider client use this decoder.
3. **Phase 4 — unified operation error** (a `ProviderError`-style type) and
   request-error classification. This is what the unary failure's HTTP
   status/header enrichment and the relay's `ErrorReport` need. Current
   stand-ins: `Wire::RequestError`, `Wire::TruncatedError`,
   `MalformedToolInput`, `DuplicateCallId`, `CompletionError` (also behind
   `PromptError.malformed_tool_input`, which stands in for upstream's
   `PromptError::Report`).
4. **Phase 6 — observation projector/slot hooks and GenAI spans.** `Encoded`
   still lacks `with_projection`/`with_analysis_only` because they need the
   observe adapter's `ObservationSink`, which belongs with the telemetry work.
5. **Phase 5 — remaining provenance work.** The stateful handle round-trips and
   the signature-slot round-trip specs behind upstream `Sealed<Reasoning>`.

### Crystal porting gotchas (learned the hard way; do not rediscover)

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
- **`shard.lock` is a pre-existing unrelated modification.** Never stage or
  commit it; stage explicit paths.
- **`OneOrMany.many` raises on an empty list** (and `StreamedTurn#choice` is
  one), so a turn the model emptied cannot be represented; `from_iter_optional`
  returns nil instead. This is why upstream's `StreamedResolution::Ignored`
  (an ignored-only reply leaves an empty assembled turn) is still unported.
- **Cleanup after a raising close.** Upstream `close_pending` returns
  `Result`, so it removes the buffered entry before returning the error.
  Crystal raises, so the removal lives in the `ensure` of a helper
  (`Turn#close_pending_slot`); anything after the raising call never runs.

### Gate baseline

```bash
crystal tool format --check src spec   # must be clean
ameba src spec                         # 261 files, 0 failures (~10 min first compile)
crystal spec                           # 2565 examples, 0 failures, 0 errors
```

Last green at the streamed invalid-tool recovery commit. `ameba` and
`crystal spec` compile the whole project; give them long timeouts.

### Trajectory

Phases 1–7 (`rig-core`'s shared data/wire/driver/error layer plus the OpenAI
family) are the bulk of the release and mostly block the others. Phases 8–11
are provider/modality follow-ups that largely do not block each other. Phases
12–13 are decisions and the release gate.

### Chunk status by phase (detail in [plans/v43.md](./v43.md))

| Phase | Focus | Status |
| --- | --- | --- |
| 0 | Delta triage and regression corpus | complete |
| 1 | Collection and usage semantics | in progress — usage/cache-cost, empty-turn validation, stream vocabulary, and the `ProviderResponseError` verdict are done; the `message.rs`/`provider_response.rs`/`streaming/mod.rs` data-shape and the `Streamed`/`Relayed` wiring are pending |
| 2 | Wire model and transport ownership | in progress — framing, the frame classifier, `Secret`, `Encoded`/`Body`, the model-listing corpus, the `wire.rs` data-model vocabulary, the synchronous reply-decode core, the `Wire` contract plus the frame-fed `Driver`, the transport reply vocabulary (`Exchange`/`Opened`/`Opening`/`Transport`), `Driver::Model` (`call` + `stream` with `Streaming::Streamed`), request validation (`Operation#validate`/`Wire::RequestError`), the completion operation (`Completion`/`Finish`/`Turn` + `Streamed#partial`/`message_id`/`reasoning_issuer`), and the buffered pending-call writer (`CallFragment`/`Pending`/`call_fragment`/`announce_pending`/`decorate_pending(_at)`/`pending_*`/`close_pending`/`drop_pending`/`DuplicateCallId`), the relayed completion stream (`Relayed`/`Streamed#into_relay`/`RelayedStream.relay`), and the OpenAI Chat stream decoder (`Thoughts` + `OpenAI::Wire::Chat`) are done; the `Encoded` observation projector hooks are Phase 6, other provider decoders and the Chat unary/`raw`/encode work are pending, and the unary failure enrichment is pending |
| 3 | Client collapse to `Provider` + `Has*` | not started |
| 4 | Operations and unified errors | in progress — `ToolOutput`/`ToolExecutionError` debug redaction done; the unified operation error, request-error classification, modality builders, credential redaction, and error-taxonomy specs are pending |
| 5 | Transcripts, ids, reasoning provenance | in progress — counter/newtype ids, the transcript validator, the reasoning-provenance primitives (`Issuer`, `SealedReasoning`, `Reasoning#sealed`, the OpenAI-family issuer helpers), the sealed-reasoning message wiring plus `replayable_to`/`replays_to`, and the Anthropic, Gemini, Ollama, Cohere, OpenAI Chat, OpenRouter, and relay-front encoders (decode attribution and request-side replay) are done; the stateful handle round-trips and signature-slot round-trip specs are pending |
| 6 | Observe scrub and telemetry spans | in progress — scrub helpers and `SseTail` are done; GenAI spans and telemetry tests are pending |
| 7 | OpenAI-family wire parity | in progress — model constants, llamacpp, Responses strict tools/citations/phase/compaction, the Responses input reasoning item's text content/signature, lenient Responses metadata decode, in-band compatible-SSE error detection, Copilot editor-identity/vision headers, the request-local tool-id spelling (`WireIds`), a large batch of OpenAI Chat unary cells, and the sans-IO streamed invalid-tool recovery (typed malformed reason + fail/retry/repair/skip with partial-turn rollback) are done; the streamed driver that feeds the provider's typed error into that recovery (and `StreamedResolution::Ignored`), plus the remaining provider diffs/cassette specs, are pending |
| 8 | Gemini caching and usage mapping | in progress — cached-content request types/client/status triage, listing ceiling, and the usage mappings are done; automatic caching enablement and fixture specs are pending |
| 9 | Anthropic, Cohere, remaining providers | in progress — model families, mid-conversation placement, and rejection-of-forced-tool-choice are done; streaming/tool/citation/cache semantics, the Cohere/VoyageAI/Doubleword/HuggingFace/Mistral/Venice deltas, `typesafeai`, and removals are pending |
| 10 | Vector stores, embeddings, loaders | in progress — distance determinism, in-memory-store fixes, image helpers, and the EPUB strip-XML port are done; WASM bounds, the builder/request/LSH diffs, embedding/loader changes, and the new store tests are pending |
| 11 | Media modalities | in progress — the audio/image/transcription builder fixes are done; provider-response normalization and the remaining builder specs are pending |
| 12 | Non-core crate splits and ECS scope | in progress — the `rig-cassette` decision is recorded; the remaining packaging decisions are pending |
| 13 | Corpus, inventory, release gate | not started |

## Session continuity

`plans/parity.md` (this file) is the single source of truth for where we are;
do not re-derive state from git history. At the start of every session:

1. Read the [Where we are](#where-we-are) block above: **Last landed**,
   **Next up**, and the **Crystal porting gotchas**. Open
   [plans/v43.md](./v43.md) for the unchecked item. The generated inventory's
   `missing` rows lag the code — verify a candidate against `spec/` before
   trusting it.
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

**If this file grows too large:** split the detailed phase lists into
`plans/parity/<area>.md`, link each here, and in this file mark each split file
complete/in-progress and name the file currently being worked in plus the next
one to start.

## Upstream Baseline

- **Repository**: `https://github.com/0xPlaygrounds/rig.git`
- **Crates**: `crates/rig-core` (v0.43.0 also splits out `rig-agent` and satellites tracked in Phase 12)
- **Pinned upstream**: `654567eb64274fca00cab86cdd32c86b9913769e` (rig-core v0.43.0); previous baseline `d5a34986a1ad57f1e9c5984b82f8d7438ffc717e` (v0.42.0)
- **Crystal release target**: `v0.43.0` (in progress); the v0.42.0 baseline is fully reconciled (3,024 ported, 289 intentional divergences, 2 partial mappings).

## v0.43.0 Parity Plan (ACTIVE — detailed checklist in [plans/v43.md](./v43.md))

**Target:** behavioral parity with Rig `v0.43.0` without claiming a Crystal release until every phase and the full parity gates are green. v0.43.0 is a large breaking architecture release (~385 changed `rig-core` paths: 191 added, 128 modified, 66 deleted). The detailed plan is [plans/v43.md](./v43.md); the delta triage is [plans/v43_phase_0_triage.md](./v43_phase_0_triage.md) with its 385-row [`v43_delta_triage.tsv`](./inventory/v43_delta_triage.tsv). Each phase is a separate red-green unit.

| Phase | Size | Focus | Exit condition |
|-------|------|-------|----------------|
| 0 | S | Delta triage and regression corpus | Every changed v0.43.0 path is assigned to one later phase and the manifests are regenerated for the new layout. |
| 1 | L | Collection and usage semantics | `NonEmpty`→`Vec` behavior and optional `Usage` counters are ported with empty-turn/absent-counter regression specs. |
| 2 | L | Wire model and transport ownership | One typed decoder and fold per wire, transport separated from decode, driver-written identity fields written exactly once. |
| 3 | L | Client collapse to `Provider` + `Has*` | Capability-trait construction stays behavior-identical after the alias tree is deleted. |
| 4 | L | Operations and unified errors | The unified operation error and request-error classification cover status, headers, body, and request id with credential redaction. |
| 5 | M | Transcripts, ids, reasoning provenance | Transcript validation, stateful id round-trips, and reasoning provenance cross record/replay/tool loops without loss. |
| 6 | M | Observe scrub and telemetry spans | Retryable truncated streams and GenAI spans for every non-completion modality are restored. |
| 7 | L | OpenAI-family wire parity | OpenAI/ChatGPT/Copilot/Ollama/Llamafile/OpenRouter diffs and refreshed provider constants are ported with fixture specs. |
| 8 | M | Gemini caching and usage mapping | Explicit/automatic context caching and the usage-mapping fixes pass Gemini fixture specs. |
| 9 | L | Anthropic, Cohere, remaining providers | New model families plus Anthropic/Cohere/VoyageAI/Doubleword/HuggingFace/Mistral/Venice/typesafeai deltas are ported or recorded. |
| 10 | M | Vector stores, embeddings, loaders | Store/request/LSH diffs and embedding/loader changes are ported with order-sensitive specs. |
| 11 | M | Media modalities | Audio/image/transcription builders and provider-response normalization are ported. |
| 12 | S | Non-core crate splits and ECS scope | Packaging decisions for `rig-cassette`/`rig-ecs`/`rig-http`/`rig-reqwest`/`rig-rmcp`/`rig-tungstenite`/`rig-typesafeai` are recorded; reachable behavior stays internal to `crig`. |
| 13 | M | Regression corpus, inventory, release gate | Inventory is reconciled, the new upstream test corpus is adopted, and local plus adversarial parity gates pass. |

### Phase 0 — Delta triage and regression corpus (complete)

- [x] Confirm the `v0.42.0..v0.43.0` `rig-core` delta (385 paths: 191 added, 128 modified, 66 deleted) and assign every changed path to exactly one later phase. Coverage: [`plans/inventory/v43_delta_triage.tsv`](./inventory/v43_delta_triage.tsv) (385 rows) and [`plans/v43_phase_0_triage.md`](./v43_phase_0_triage.md).
- [x] Regenerate `plans/inventory/rust_source_parity.tsv` and `plans/inventory/rust_test_parity.tsv` for the v0.43.0 layout (`./scripts/ensure_parity_plan.sh . vendor/rig/crates/rig-core rust auto 1`). The curated `rust_port_inventory.tsv` is reconciled to v0.43.0 in Phase 13.
- [x] Seed the provider-neutral regression corpus under `spec/fixtures/v43/` (usage-counter presence, empty-turn boundary, wire decoder/fold, driver-written identity, transcript validator, Responses lifecycle, websocket handshake rejection) and consume it in `spec/crig/v43_phase_0_fixtures_spec.cr`.
- [x] Enumerate the removed v0.42 compatibility surfaces (`wasm_compat`, `http_client/*`, `providers/internal/*`, duplicated tool/error surface, `llamafile`, `NonEmpty`) with a Crystal disposition for each (see the triage document).

### Phase 1 — Collection and usage semantics (in progress)

- [x] Port the v0.43 `CacheCost`/`CacheRates` cache-cost arithmetic (upstream #2629, #2631): `from_usage` treats unreported usage counters as zero and never underflows, plus `prompt_tokens`, `usd`/`uncached_usd`/`saving`, and additive run sums. Coverage: `spec/crig/completion/cache_cost_spec.cr`, ported first from upstream `cache_cost/tests.rs`.
- [x] One meaning for `Usage` on Gemini (upstream #2631): unary `generateContent` and streamed usage fold the hosted-tool prompt into input, the thoughts into output, and compute the total as their sum (not the provider's `totalTokenCount`), reporting cached/reasoning beside input/output. Coverage: `spec/crig/providers/gemini/usage_metadata_spec.cr`.
- [x] One meaning for `Usage` on the OpenAI-compatible Chat wire (upstream #2631): `cache_write_tokens` maps to cache-creation input, a top-level `num_cached_tokens` is the fallback for cached input (structured wins), and `audio_tokens` beside the prompt fold into input when the parts match the total. Coverage: `spec/crig/providers/openai/chat_usage_spec.cr`.
- [x] One meaning for `Usage` on the OpenAI Responses wire (upstream #2631): `ResponsesUsage::InputTokensDetails` carries `cache_write_tokens` and maps it to `cache_creation_input_tokens`, summing write counts across merged stream records. Coverage: `spec/crig/providers/openai/responses_usage_spec.cr`.
- [x] One meaning for `Usage` on the Doubleword dialect (upstream #2631): the `reliable_reasoning_count: false` quirk leaves `reasoning_tokens` unreported on the unary and streamed paths. Coverage: `spec/crig/providers/doubleword_usage_spec.cr`.
- [x] Anthropic streaming carries `message_start`'s cache counters onto a sparse terminal (upstream #2631): an output-only `message_delta` keeps `message_start`'s create/read counts, while an explicit terminal zero overrides them. Coverage: `spec/crig/providers/anthropic/streaming_usage_spec.cr`.
- [x] Represent absent `Usage` counters explicitly (upstream #2535, #2631): `Crig::Completion::Usage` holds `Int64?` counters so a missing counter is distinct from a reported zero, `is_reported?` follows upstream presence, serialization omits absent counters, and `+`/`add!` preserve presence via `add_counter`. Affected provider mappings (Cohere, OpenRouter) stop defaulting absent cache counters to zero. Coverage: `spec/crig/completion/usage_presence_spec.cr`.
- [x] Validate empty turns at the request boundary rather than at construction (upstream #2640): `CompletionRequest#validate_message_content` rejects an empty chat history / empty user or assistant message / empty tool result, naming the role and index (and tool-result position), as a `RequestError`-classified `CompletionError`, while `System` content and a one-empty-text-block tool result are accepted; the builder's `send`/`send_async`/`stream`/`stream_async` run it before the model is called. Coverage: `spec/crig/completion/request_validation_spec.cr` (ported from `completion/request/tests.rs`). The `OneOrMany` compatibility shims remain an in-progress boundary.
- [x] Add regression specs for empty turns, absent/zero counters, and mixed present/absent usage across completion and streaming responses. Coverage: `spec/crig/completion/request_validation_spec.cr` (empty turns) and `spec/crig/completion/usage_presence_spec.cr` (absent/zero and mixed present/absent counters through a `CompletionResponse` and a streamed terminal).
- [x] Port the v0.43 stream vocabulary (upstream #2419, #2617): the typed `Part`/`PartKind`/`StreamEvent`/`Item(E)` event model, the content-redacted `UnknownPayload` (rendering exposes no payload content and serialization stays transparent), the `SequenceError` taxonomy, and `Transcript` (parse/parse_prefix/from_items/push/check_closed) that refuses `UnknownPart`/`EndedTwice`/`WrongKind`/`Unclosed` in exactly the writer-order the upstream tests pin. Coverage: `spec/crig/streaming/event_spec.cr` and `spec/crig/streaming/unknown_payload_spec.cr` (ported from `streaming/event/tests.rs` and `streaming/unknown_payload_tests.rs`). Upstream `Result` returns are expressed as `SequenceError` exceptions (Crystal divergence matching `Transcript.validate_canonical`).
- [x] Port the `ProviderResponseError` machine-code and retry verdict (upstream #2582, #2631): `body_code` reads the first nonempty string at `error.code`/`error.status`/`error.type`, `machine_code` prefers the transport's own code, `retryable_status` classifies 408/425/429 and 5xx, `with_status` fills an absent status without overwriting a captured one, `retryable?` is a refusal-short-circuited status/transient verdict, and `CompletionError#retryable?` delegates to it. Coverage: `spec/crig/provider_response_code_spec.cr` (ported from `provider_response/tests.rs`). The `deny_unknown_fields` decode and numeric `StatusCode` range validation remain a documented divergence.
- [ ] Wiring the stream vocabulary into provider decoders and the `Streamed`/`Relayed` surface, and the remaining assistant-content/provider-response data-shape (the large `message.rs`/`provider_response.rs`/`streaming/mod.rs` rewrite), is still pending.

### Phase 2 — Wire model and transport ownership (in progress)

- [x] Port the framing boundary (upstream #2538): `Framing` (`Sse`/`Ndjson`/`Whole`), `WireFrame` (`Text`/`Bytes` with lossy `as_str` and UTF-8-aware `from_bytes`), `SseFramer`, `NdjsonFramer`, and `SseEvent` under `Crig::HttpClient`. A pure push-framer splits reply bytes into frames with no transport access, so buffered and streamed replies share one decoder. The SSE grammar is WHATWG-exact (a leading BOM ignored even split across chunks, LF/CRLF/bare-CR line endings, comment lines, id persistence / retry non-persistence, blank-line dispatch that resets the event type, incomplete events left pending with no EOF flush), and NDJSON yields terminated lines plus a final unterminated line through `finish`. Coverage: `spec/crig/http_client/framing_spec.cr` (ported from `rig-http/src/http_client/framing/tests.rs`).
- [x] Port the shared frame classifier and `WireEvent` triage (upstream #2617, #2258): `Crig::Wire::WireEvent(T)` (`Known`/`Unknown`/`Corrupt`, `map`, `unrecognized`, `malformed`) plus `Crig::Providers::Internal::Wire` (`classify_tagged_frame`, `classify_chat_completions_frame`, `classify_marker_keyed_frame`, `classify_untyped_line`). A recognized frame must pass typed decoding or is `Corrupt` (never a skippable `Unknown`); valid non-object JSON is `Unknown` on every classifier; a duplicated discriminator key (where values select a type) is `Corrupt`; and the marker-keyed cold path names its frame by joined top-level keys. Coverage: `spec/crig/providers/internal/wire_spec.cr` (ported from `providers/internal/wire/tests.rs`).
- [x] Port `Crig::Wire::Secret` (upstream #2613, #2546): a credential whose rendering (`inspect`/`to_s`) and serialized form are always `[redacted]`, equality compares the stored value, `expose` returns it unredacted, and deserializing the `[redacted]` sentinel yields an empty credential (`empty?`) so a reloaded config carries no key. Coverage: `spec/crig/wire/secret_spec.cr` (ported from the `Secret` cells of `wire/secret/tests.rs`; the provider-config round-trip legs await the `Wire`/`Encoded` encode layer).
- [x] Port `Crig::Wire::{Encoded, Body}` (upstream #2613, #2546): `Encoded` is the data-only request a wire builds — method/path, `Framing`, optional request-id header, relaxed content type, route, and body — whose rendering (`inspect`/`to_s`) shows only the request method and URI path, never scheme, authority, query, header values or bodies; `Body` (`Bytes`/`Multipart`/`empty`) renders only its shape and size. Coverage: `spec/crig/wire/encoded_spec.cr` (ported from the `encoded_debug_excludes_every_non_path_request_surface` cell of `wire/secret/tests.rs` plus the `Body` rendering contract). The encode-side builder, the projector/analysis-only hooks, and the `Descriptor`/`Capabilities`/`Reply`/`Flow` model remain pending.
- [x] Port the v0.43 model-listing corpus and close the `ModelInfo` metadata gap (upstream #2613): `Crig::Model::ModelInfo`/`ModelList` gain the provider-reported `max_output_tokens` (distinct from `context_length`, never applied to requests), and `Crig::ModelListingError`'s response-body preview/parse-error context is pinned. Coverage: `spec/crig/model/listing_spec.cr` (ported from the portable cells of `model/listing/tests.rs`; the `with_route`/`report()` route cells await the unified `ProviderError`/`ErrorReport` surface).
- [x] Port the classifier composition helpers (upstream #2617, #2258): `classify_with_repair` retries once after a repair and maps the unrepairable/still-corrupt outcomes, `classify_or` consults a fallback only after a `Corrupt` first pass and preserves the first error when the fallback is `Unknown`, and `classify_or_untagged` only falls back when the frame lacks the tag. Coverage: `spec/crig/providers/internal/wire_repair_spec.cr` (characterization; upstream documents these contracts but has no dedicated test cells).
- [x] Port the `wire.rs` data-model vocabulary (upstream #2538, #2613): `Crig::Wire::Mode` (`Unary`/`Streaming`), `Flow` (`More`/`Ended`), `Reply` (`provider`/`raw`/`provider_request_id`), `Capabilities` (`completion`/`embedding`/`rerank`/`declaring`/`honour_declaration`), `Descriptor` (name/model/capabilities/telemetry), and `Call` (wire/mode/instrument), plus the `Crig::Completion::ProviderCapabilities` value type and the `Crig::Telemetry::GenAiOperation` enum they name. `honour_declaration` raises `MismatchedDimensionsError` (the Crystal expression of upstream `ProviderError::MismatchedDimensions`, ahead of the Phase 4 error unification) for the first width differing from a positive caller declaration, treating `nil`/zero as unknown; the Rust `Ended` ownership proof has no Crystal equivalent, so `Flow` is a plain enum. Coverage: `spec/crig/wire/wire_model_spec.cr`, `spec/crig/wire/capabilities_spec.cr`, `spec/crig/completion/provider_capabilities_spec.cr` (ported from `completion/request/tests.rs`), and `spec/crig/telemetry/gen_ai_operation_spec.cr`.
- [x] Port the synchronous reply-decode core (upstream #2538, #2613): `Crig::Wire::Operation` (an abstract marker whose concrete operations name `Request`/`Event`/`End`/`Response`/`Fold` with aliases) and `Infallible`; the `Wire::Fold` structural contract; `Crig::Operation::Whole` (a whole-answer fold); `Wire::Shared` (the reply's fold/items/end/raw/request-id/document/route state); `Wire::Out` (the reply writer: `raw`/`end`/`event`/`unknown`); the abstract `Wire::Decoder` (`classify`/`decode`/`eof`, whose default `eof` raises `TruncatedError` for upstream's `ProviderError::Truncated`); and the `Wire::Json` whole-document decoder (`classify` decodes the document then the end — invalid JSON, or a recognized document that fails typed decoding, is `Corrupt` — and `decode` writes the document as `raw` and ends the reply). Crystal's missing associated types and lifetimes are documented: `Op`'s parts are threaded as explicit type parameters, a fold is structural rather than a trait, and the `'id` writer brand has no equivalent. Coverage: `spec/crig/wire/operation_spec.cr` and `spec/crig/wire/json_decoder_spec.cr` (characterization; upstream exercises these only through the driver).
- [x] Port the `Wire` contract and the frame-fed driver core (upstream #2538, #2613): `Crig::Wire::Wire` (a structural contract — a wire declares `alias Op`/`Frame`/`Payload` and responds to `describe`/`encode`/`decoder`) and `Crig::Driver` (`triage` maps `Known`/`Unknown`/`Corrupt` to an event item / an unknown item / the error that ends the reply; `step` classifies and decodes one in-hand frame; `feed` runs frames until the provider's end and raises `TruncatedError` at EOF; `settle` absorbs event items into the fold and finishes with the provider's end; `decode_frames`/`decode_body` decode a reply without a transport). `settle` keeps the reply's `raw` unless it is null, when the decoder's recorded document stands, and passes the driver's provider/request-id through to the fold's `finish`. The decoder's own event type is threaded separately from the operation's (`DE` vs `E`) because Crystal has no associated types. Coverage: `spec/crig/driver/driver_spec.cr` (characterization; upstream exercises these through the async `Model`/`Streamed`).
- [x] Port the transport reply vocabulary and the unary `Model` (upstream #2538, #2613): `Crig::Wire::Exchange` (the mode a send reads in), `Wire::Opened` (a reply's frames plus the transport-owned request id/status/headers/route/document; an empty request id is no id), `Wire::Opening` (`ready`/`failed`; nothing is sent until it is read), the `Wire::Transport` structural contract (`send(payload, exchange) : Opening(Frame)`), and `Crig::Driver::Model(W, T)` (`name`/`id`/`capabilities` from the descriptor, and `call`, which opens the reply, writes the transport's request id/document/route onto the shared state exactly once, feeds the frames, and folds — the whole body is the reply's `raw`, else the decoder's record). Coverage: `spec/crig/driver/model_spec.cr` (characterization; upstream exercises `Model` through the async `Streamed`, so the transport is a synchronous test double).
- [x] Port the streaming driver (upstream #2538, #2613): `Crig::Streaming::Streamed` (a synchronous reading of the upstream async stream — it holds the opening, the shared state, the decoder, and the provider; `next_item` lazily opens the reply on the first read, processes one frame at a time, yields each `Item(Event)`, absorbs events into the fold, and raises the error that ends it; `finish` drains the reply, builds the `Reply` with the driver's provider/raw/request-id, and folds) and `Crig::Driver::Model#stream` (which encodes, sends via the transport in `Streaming` mode, and returns a `Streamed`; nothing is sent until the stream is first read). Coverage: `spec/crig/driver/streamed_spec.cr` (characterization; the transport is a counting test double so the lazy open is observable).
- [x] Port the operation's request-validation boundary (upstream #2538): `Crig::Wire::Operation#validate(request)` accepts every request by default, and an operation may raise `Crig::Wire::RequestError` (the pre-Phase-4 expression of `ProviderError::Request`, always a request failure); `Driver::Model#call`/`#stream` run it before encoding, so a rejected request reaches no wire or transport. Coverage: `spec/crig/driver/validation_spec.cr` (ported from `driver/tests.rs`'s `a_request_the_operation_rejects_never_reaches_the_transport`).
- [x] Port the completion operation's fold and writer (upstream #2538): `Crig::Operation::Completion`, `Finish`, `Turn` (text/reasoning/tool-call drafts, argument accumulation bounded by `MAX_TOOL_INPUT_BYTES`, `Seal`, `IfMalformed`, `MalformedToolInput`), the `Out` completion writer pass-throughs (slots instead of move-only handles), and `Wire::Fold#close` so the frame that ends a reply closes its open parts. Coverage: `spec/crig/operation/completion_spec.cr`.
- [x] Port the completion `Streamed` surface (upstream #2538): `partial`/`message_id`/`reasoning_issuer`, and a frame that ends the reply drains the items it wrote first. Coverage: `spec/crig/operation/completion_spec.cr`.
- [ ] The buffered pending-call writer (`call_fragment`/`announce_pending`/`decorate_*`/`pending_*`/`close_pending`/`drop_pending`), `Relayed` (`Streamed.relay`/`into_relay`), the observation projector/slot hooks, and the unary failure's HTTP-status/header enrichment are still pending.

### Phase 4 — Operations and unified errors (in progress)

- [x] Redact `ToolOutput` in its debug rendering (upstream #2589): `Crig::Tool::ToolOutput#inspect` (and `to_s`) reports only the content count and kinds (`text`/`json`/`image`), never the tool content, so a text block, a JSON block, or an image's bytes never leak into logs or failure output. Coverage: `spec/crig/tool/output_debug_spec.cr` (ported from `tool/output/debug_tests.rs`).
- [x] Redact `ToolExecutionError` in its debug rendering (upstream #2589): `Crig::Tool::ToolExecutionError#inspect` reports kind/retryable/code/http-status/refusal but renders `model_output` as `"<redacted>"` and shows only `source_configured`, never the model feedback, the message, or the source's detail. Coverage: `spec/crig/tool/result_debug_spec.cr` (ported from the `envelope_is_classified_cloneable_downcastable_and_redacted` cell of `tool/result/tests.rs`).

### Phase 5 — Transcripts, ids, and reasoning provenance (in progress)

- [x] Port the counter/newtype ids (upstream #2419): `Crig::RunId` (a nonzero process-local counter with transparent integer serde, decimal `parse`, `RunId(42)` debug, and `from_raw(0)` → nil) and `Crig::ConversationId` (a transparent string key) plus `Crig::ParseIdError`; `HookContext#run_id` now carries the counter `RunId`. Coverage: `spec/crig/id_spec.cr` (ported from `id/tests.rs`). Owned dispatch has no Crystal equivalent (the GC owns the erased model handles).
- [x] Port the transcript validator (upstream #2403): `Transcript.validate_canonical` rejects consecutive assistant messages, unanswered tool-call ids, and orphan tool results with the offending index and call id; system messages reset the consecutive-assistant check but retain pending calls, and duplicate call ids count once. `Transcript.tool_result_output`/`tool_result_message` shape real and synthetic tool results. Coverage: `spec/crig/transcript_spec.cr` (ported from `transcript/validator_tests.rs`).
- [x] Port the reasoning provenance primitives (upstream #2580): `Crig::Completion::Issuer` accepts a value exactly, or every issuer under a family name ending in `/`; `Crig::Completion::SealedReasoning` seals reasoning to its issuer and `open`/`open_for` gate it through `Issuer#accepts`, serializing the issuer beside the flattened reasoning and requiring it back — so reasoning persisted before it was sealed (naming a `provider`, or no issuer) does not load; `Reasoning#sealed` builds one; and `Crig::Providers::OpenAI::Wire.upstream_reasoning_issuer`/`replay_reasoning_issuers` keep Claude as `anthropic` while scoping every other relayed family to `<gateway>/<vendor>`. Coverage: `spec/crig/completion/reasoning_provenance_spec.cr` and `spec/crig/providers/openai/reasoning_issuer_spec.cr` (ported from `completion/message/identity.rs` and `operation/completion/tests.rs`). The stateful handle round-trips remain pending.
- [x] Wire the sealed reasoning into the message data shape and the replay scope (upstream #2578, #2580): `AssistantContent#reasoning_issuer` carries the `Issuer` that sealed a reasoning part, with serialization writing the `issuer` beside the reasoning and `from_json` reading it back (so reasoning persisted before it was sealed loads with no issuer); `Message#replays_to(issuers)` is false only for an assistant message whose every part is reasoning none of the issuers opens; and `CompletionRequest#replayable_to(issuers)` keeps the messages that replay, raising a `RequestError`-classified `CompletionError` when nothing is left to send. Coverage: `spec/crig/completion/reasoning_replay_spec.cr` (ported from `operation/completion/tests.rs` and `completion/message.rs`). Crystal keeps the reasoning value and its issuer side by side rather than a Rust `Sealed<Reasoning>` (documented divergence), so unsealed reasoning is representable and simply never replays.
- [x] Wire the sealed reasoning into a provider encoder (upstream #2580): the Anthropic dialect attributes the thinking/redacted-thinking blocks it decodes to its own `ISSUER` (`"anthropic"`), and `AnthropicCompletionRequest.from_params` replays the request through `replayable_to([Issuer("anthropic")])` while `anthropic_content_from_assistant_content` drops any reasoning part sealed to another service (or left unsealed) — so only reasoning Anthropic issued reaches its wire. Coverage: `spec/crig/providers/anthropic/reasoning_issuer_spec.cr` (ported from `operation/completion/tests.rs`'s `anthropic_replays_only_its_own_reasoning`).
- [x] Wire the sealed reasoning into the Gemini encoder (upstream #2580): `Gemini::ISSUER` (`"gemini"`) is the provider name a decoded thought part is sealed to, and `Gemini.create_request_body` replays the request through `replayable_to([Issuer("gemini")])` while `Content.from_assistant_content` drops any reasoning part sealed to another service (or left unsealed) — so only reasoning Gemini issued reaches its wire. Coverage: `spec/crig/providers/gemini/reasoning_issuer_spec.cr` (ported from `operation/completion/tests.rs`'s `gemini_replays_only_its_own_reasoning`).
- [x] Wire the sealed reasoning into the Ollama encoder (upstream #2580): `Ollama::ISSUER` (`"ollama"`) is the provider name decoded thinking is sealed to, `OllamaCompletionRequest.from_request` replays the request through `replayable_to([Issuer("ollama")])`, and `Message.from_core_assistant_message` drops a reasoning part sealed to another service (or left unsealed) rather than sending it as `thinking`. Coverage: `spec/crig/providers/ollama/reasoning_issuer_spec.cr` (ported from `operation/completion/tests.rs`'s `a_local_runtime_replays_only_its_own_reasoning` and the Ollama wire's `replayable_to`).
- [x] Wire the sealed reasoning into the Cohere encoder (upstream #2580): `Cohere::ISSUER` (`"cohere"`) is the provider name a decoded thinking block is sealed to, `CohereCompletionRequest.from_request` replays the request through `replayable_to([Issuer("cohere")])`, and `Message.from_core_assistant_message` skips a reasoning part sealed to another service (or left unsealed) rather than sending it as a thinking block. Coverage: `spec/crig/providers/cohere/reasoning_issuer_spec.cr` (ported from the Cohere wire's `replayable_to` and completion's `reasoning.open(&ISSUER)`).
- [x] Wire the sealed reasoning into the OpenAI Chat encoder (upstream #2580): `OpenAI::ISSUER` (`"openai"`) is the provider name a decoded `reasoning_content` is sealed to, `Chat::CompletionRequest.from_openai_request_params` replays the request through `replayable_to`, and `Chat::Message.from_core_message` skips a reasoning part sealed to another service (or left unsealed). Coverage: `spec/crig/providers/openai/chat_reasoning_issuer_spec.cr` (ported from the OpenAI wire's `replayable_to`/`issued_by` and `operation/completion/tests.rs`). The codec's default issuer is `"openai"`; each relaying dialect now names its own gateway (see the relay-front item below).
- [x] Record an OpenRouter reply's upstream reasoning family (upstream #2580): `OpenRouter::GATEWAY` names the gateway, and `CompletionResponse#to_completion_response` seals each decoded reasoning part (both the `reasoning_details` groups and a plain `reasoning` field) to `OpenAI::Wire.upstream_reasoning_issuer("openrouter", model)` — so Claude reasoning is `anthropic` and every other family is `openrouter/<vendor>`. Coverage: `spec/crig/providers/openrouter/reasoning_issuer_spec.cr` (ported from `operation/completion/tests.rs`'s `openrouter_reasoning_records_its_upstream_family`).
- [x] Replay only the reasoning an OpenRouter request may send (upstream #2580): `CompletionModel.build_request` derives the issuers from `OpenAI::Wire.replay_reasoning_issuers("openrouter", model, upstream: true)` — the requested model's family plus reasoning stamped with the gateway alone — runs `replayable_to` on the request, and passes the issuers to `Message.from_core_message`, which leaves out a reasoning part sealed to another service (or unsealed). Coverage: `spec/crig/providers/openrouter/reasoning_replay_spec.cr` (ported from `operation/completion/tests.rs`'s `openrouter_replays_only_its_own_reasoning` and its `history`/`assert_scoped` helpers).
- [x] Scope the remaining relay fronts to their own issuer (upstream #2580): `Chat::OpenAIRequestParams` carries the dialect's `gateway` (default `"openai"`) and `upstream_reasoning_issuer` flag and derives its issuers from `OpenAI::Wire.replay_reasoning_issuers`, so `from_openai_request_params` replays the request through `replayable_to` and filters reasoning parts with those issuers; `Message.from_core_message` takes the issuers (defaulting to `"openai"`) and `Message#to_core_message` seals a decoded `reasoning_content` to the codec's issuer. Azure (`azure.openai`), Groq, Hyperbolic, Doubleword, and the direct `from_core_message` dialects (Moonshot, Minimax, Z.AI, Xiaomi MiMo, Copilot, Perplexity, Together) now name their own gateway, and DeepSeek gained `DeepSeek::ISSUER` (`"deepseek"`) with decode sealing, encode filtering, and a request `replayable_to` — so reasoning issued by one service (or left unsealed) never reaches another's wire. Coverage: `spec/crig/providers/openai/relay_reasoning_issuer_spec.cr` and `spec/crig/providers/deepseek_reasoning_issuer_spec.cr` (ported from `operation/completion/tests.rs`'s `deepseek_replays_only_its_own_reasoning`).

### Phase 6 — Observe scrub and telemetry spans (in progress)

- [x] Port bounded SSE tail-byte counting (upstream #2502): `Crig::Observe::SseTail` counts bytes after the most recent SSE event delimiter across body chunks without retaining frame data; a leading BOM is ignored even split across chunks, LF/CRLF/bare-CR delimiters and blank lines are chunking-independent, and a partial trailing frame stays counted. Coverage: `spec/crig/observe/sse_tail_spec.cr` (ported from `observe/sse_tail/tests.rs`).
- [x] Restore the observe scrub helpers (upstream #2502): `Crig::Observe.diagnostic_url_secrets` extracts a URL's credentials (userinfo and named query secrets, raw and percent-decoded) and `Crig::Observe.scrub_diagnostic` redacts a diagnostic carrying a secret or sensitive marker, truncates one over 512 characters, and strips control characters. Coverage: `spec/crig/observe_spec.cr` (ported from `observe/adapter/tests.rs`). Treating a truncated stream as retryable remains pending.

### Phase 7 — OpenAI-family wire parity (in progress)

- [x] Refresh the Ollama model catalog (upstream #2156, part of #2530): expose the current embedding constants (`mxbai-embed-large`, `bge-m3`, `embeddinggemma`, `qwen3-embedding`) and completion constants (current Llama, Mistral, Gemma, Qwen, DeepSeek, gpt-oss, and Phi families), and extend `model_dimensions_from_identifier` with `mxbai-embed-large`→1024, `bge-m3`→1024, and `embeddinggemma`→768. Coverage: `spec/crig/providers/ollama/model_catalog_spec.cr`.
- [x] Refresh the Groq and Moonshot model constants (upstream #2424, #2459, #2465, part of #2530): Groq's retired chat catalogue is replaced by the current gpt-oss/Qwen/MiniMax models (plus the enterprise Llama ids) and `distil-whisper-large-v3-en` is dropped; Moonshot's discontinued Kimi ids are replaced by `KIMI_K3`/`KIMI_K2_7_CODE`/`KIMI_K2_7_CODE_HIGHSPEED`/`KIMI_K2_6`. Coverage: `spec/crig/providers/provider_model_constants_spec.cr`.
- [x] Replace `Llamafile` with `Crig::Providers::Llamacpp` (upstream #2382): the `LLaMA_CPP` identifier, `LLAMACPP_API_BASE_URL`/`LLAMACPP_API_KEY` config over an OpenAI-compatible `/v1` client, and the typed `Timings`/`CompletionResponse` that keep llama.cpp server timings beside the flattened OpenAI-shaped payload. Coverage: `spec/crig/providers/llamacpp_spec.cr`, `spec/crig/providers/llamacpp/completion_spec.cr` (ported first from `providers/llamacpp/completion/tests.rs`); the old `Llamafile` module and spec are removed.
- [x] Always send `strict` on Responses function tools and opt strict mode in explicitly (upstream #2477 via #2530): function tools serialize `strict: false` explicitly (an omitted `strict` means "attempt strict mode"), `strict_function`/`with_strict` sanitize schemas (`additionalProperties: false`, every property required) and emit `strict: true`, hosted tools never serialize `strict` or `parameters`, core tool definitions convert non-strict by default, and `ResponsesCompletionModel#with_strict_tools` normalizes every request tool. Coverage: `spec/crig/providers/openai/responses_tool_strict_spec.cr` (ported first from `responses_api/tests.rs`) plus the nullable-strict deserialization in `spec/crig/providers/openai/strict_null_spec.cr`.
- [x] Chat Completions assistant messages decode both `reasoning` and `reasoning_content` keys independently (upstream #2636): relaying gateways that surface a `reasoning_content` behind a `reasoning` key no longer drop reasoning — `reasoning_content.or(reasoning)` wins on both the unary assistant message and the streamed delta, and serialization keeps a single `reasoning_content` key. Coverage: `spec/crig/providers/openai/chat_reasoning_keys_spec.cr` (ported first from `completion/tests.rs` `assistant_reasoning_keys_decode_independently` and `assistant_reasoning_from_both_keys_serializes_as_reasoning_content`).
- [x] Responses streaming citations (upstream #2636, second half): the shared Responses streaming decoder attaches a message item's `output_text` extras (citation annotations) to the text part its deltas built, in content-part order, from `output_item.done`, falling back to the terminal `response.completed` for items no item snapshot covered, once per item; empty annotations add no params. Coverage: `spec/crig/providers/openai/responses_streaming_citations_spec.cr` (ported first from `responses_api/streaming/tests.rs`).
- [x] Publish a message stated only by snapshots (upstream #2636): a terminal `response.completed` message no delta built is published from the snapshot (text parts concatenated, extras merged), and a part's extras are copied rather than shared so merging one text part never mutates another. Coverage: `spec/crig/providers/openai/responses_streaming_citations_spec.cr`.
- [x] Preserve assistant message phase across streamed and multi-message turns (upstream #2639): `OutputMessage` captures `phase`; the unary fold stamps each message item's `phase` (and its `message_id` when a reply carries several items) onto its text blocks' own-wire extras; replay lifts `phase`/`message_id` back onto the assistant input item, joins text blocks that name one item, and never lets `phase` ride user or system messages; the streamed decoder attaches a message item's `phase` to the text its deltas built from `output_item.added`, `output_item.done`, or the terminal. Coverage: `spec/crig/providers/openai/responses_phase_replay_spec.cr` (ported first from `responses_api/stateless_replay_tests.rs` and `responses_api/streaming/tests.rs`). Attaching a streamed `message_id` for several message items remains a separate gap.
- [x] Recover a unary OpenAI Chat turn whose tool arguments were truncated (upstream #2532, rig#2354): under a `length` terminal, a call whose arguments were empty or malformed is dropped at decode while text/usage/id/finish-reason survive; under other terminals the unusable call stays loud; empty/`null` arguments are parameterless and object/`null` payloads pass through; a non-`function` tool-call `type` stays loud even beside truncated arguments. Coverage: `spec/crig/providers/openai/tool_call_truncation_spec.cr` (ported from `providers/openai/completion/tests.rs`).
- [x] Preserve Responses compaction items for stateless replay (upstream #2269, part of #2532): `InputContent::Compaction` and `Output::Compaction` round-trip the opaque `/responses/compact` item verbatim on both sides of the wire (the `type` tag is stripped from the payload and reinserted on serialization), a `compaction` output item contributes no rig-level content, and a streamed `compaction` (or any unmodeled) output item reaches the consumer verbatim as a raw unknown choice. Coverage: `spec/crig/providers/openai/responses_compaction_spec.cr` and `spec/crig/providers/openai/responses_streaming_unknown_spec.cr` (ported first from `responses_api/stateless_replay_tests.rs` and `responses_api/streaming/tests.rs`).
- [x] Map the OpenAI-compatible `model_length` finish reason to truncation (upstream #2613): `FinishReason.from_wire("model_length")` is `Length`, joining `length`/`max_tokens` under `truncated_output?`, while `stop`/`tool_calls` stay non-truncation and an unknown spelling is preserved verbatim. Coverage: `spec/crig/providers/openai_compatible_finish_reason_spec.cr` (ported from `providers/internal/openai_chat_completions_compatible/tests.rs`).
- [x] Public OpenAI `CompatibleEmbeddingResponse` shape (upstream #2613): the strict `EmbeddingResponse` requires `usage`, while the public `CompatibleEmbeddingResponse` defaults a missing `object`/`model` to `""` and tolerates a missing `usage`. Coverage: `spec/crig/providers/openai/embedding_response_spec.cr` (ported from `providers/openai/embedding/tests.rs`).
- [x] Port the OpenAI Chat plain-text history helpers (upstream #2613): `Chat.flatten_text_content_parts` folds `text`/`refusal` content parts to one string, and `Chat.sanitize_plain_text_history` removes tool messages/assistant tool calls/reasoning, drops empty assistant turns, optionally strips names and flattens content, and (with `merge_same_role`) joins adjacent same-role text turns with newlines. Coverage: `spec/crig/providers/openai/plain_text_history_spec.cr` (ported from `providers/openai/completion/tests.rs`).
- [x] Keep OpenAI Chat history system messages and place document context after leading system messages (upstream #2613): a history system message converts to a `system` Chat message (previously dropped), and a request's document context is inserted after any leading system messages rather than ahead of them, appearing exactly once. Coverage: `spec/crig/providers/openai/chat_document_placement_spec.cr` (ported from `providers/openai/completion/tests.rs`).
- [x] Drop the OpenAI Chat `tool_choice` when no tool is advertised (upstream #2613): the wire refuses a choice beside an empty `tools`, so a turn with none carries no choice while a turn with tools keeps it. Coverage: `spec/crig/providers/openai/chat_tool_choice_spec.cr` (ported from `providers/openai/completion/tests.rs`).
- [x] Retain the OpenAI Chat reply's `service_tier` (upstream #2613): the Chat `CompletionResponse` carries the `service_tier` a live reply reported. Coverage: `spec/crig/providers/openai/chat_service_tier_spec.cr` (ported from `providers/openai/completion/tests.rs`).
- [x] OpenAI Chat document `file` content parts (upstream #2613): a PDF document serializes as `{"type":"file","file":{"file_data":"data:application/pdf;base64,…","filename":"document.pdf"}}` and a provider file id as `{"type":"file","file":{"file_id":…}}`, while a non-PDF document stays literal text and a URL/raw PDF is refused; a mixed text + PDF user message keeps both parts, and a wire `file` part deserializes back. Coverage: `spec/crig/providers/openai/document_file_part_spec.cr` (ported from the document cells of `providers/openai/completion/tests.rs`).
- [x] Defer OpenAI Chat `response_format` with advertised tools (upstream #2613): an `output_schema` is mapped to `response_format` only when the dialect composes it with tools, no tools are advertised, or a tool result already exists in history — otherwise it is omitted so it never suppresses the tool calls. `OpenAIRequestParams`/`CompletionModel` carry `supports_response_format` (default true) and `response_format_with_tools` (default false). Coverage: `spec/crig/providers/openai/response_format_deferral_spec.cr` (ported from `providers/openai/completion/tests.rs`).
- [x] Per-provider gate on images in OpenAI Chat `role:"tool"` messages (upstream #2613): a tool-result image serializes as an `image_url` part (data URI for base64, URL for a URL; raw/file-id/unknown refused) and forces array form so it is never flattened away, while a provider with `supports_image_tool_results` false refuses locally naming the Responses API and `SUPPORTS_IMAGE_TOOL_RESULTS`. `OpenAIRequestParams`/`CompletionModel` carry the flag. Coverage: `spec/crig/providers/openai/image_tool_result_gate_spec.cr` (ported from `providers/openai/completion/image_tool_result_gate_tests.rs`).
- [x] Tell two distinct OpenAI Chat streamed tool calls at one `index` apart (upstream #2617): `Streaming::ToolCall#evicts?` reports a second call when a fragment carries a new non-empty id and name over a non-empty existing id/name and either a different name or an argument-less opening fragment; the Chat accumulation drops the open slot before merging such a fragment, so two calls under one index no longer concatenate. Coverage: `spec/crig/providers/openai/streaming_tool_call_evicts_spec.cr` (ported from `providers/openai/wire/dto/tests.rs`).
- [x] Rejected WebSocket upgrades keep status, headers, body, and request id (upstream #2314, #2315, #2210): the Responses websocket session performs the upgrade by hand so a refused handshake surfaces the ordinary HTTP refusal's status, headers, body, and request id, and a connection that never reached a provider reports no provider response. Coverage: `spec/crig/providers/openai/responses_api/websocket_handshake_rejection_spec.cr` (ported first from `tests/websocket_handshake_rejection.rs`).
- [x] Refresh the Anthropic model families and their defaults (upstream #2530, part of #2505/#2506): add the `CLAUDE_FABLE_5_1`, `CLAUDE_FABLE_5`, `CLAUDE_OPUS_5`, `CLAUDE_SONNET_5`, and `CLAUDE_OPUS_4_8` constants, treat `claude-sonnet-4-6` as a 128K model, and extend mid-conversation system-role support to Fable 5.x, Opus 5, and Opus 4.8 (Sonnet 5 excluded). Coverage: `spec/crig/providers/anthropic/model_families_spec.cr` (ported first from `providers/anthropic/completion/tests.rs`).
- [x] OpenAI Responses prompt-cache controls (upstream #2531): `AdditionalParameters` carries `prompt_cache_key`/`prompt_cache_retention` so configured cache affinity and retention reach the wire; unset fields are omitted. Coverage: `spec/crig/providers/openai/responses_prompt_caching_spec.cr`.
- [x] OpenAI Chat output-cap spelling (upstream `is_openai_reasoning_model`): GPT-5+ and the numeric o-series get `max_completion_tokens` instead of the rejected legacy `max_tokens`; other models keep the legacy key, and a caller-supplied modern cap wins. Coverage: `spec/crig/providers/openai/chat_output_cap_spec.cr`.
- [x] Tolerant OpenAI Chat response decode for Copilot fronts: a missing envelope `object`/`created` and a choice's missing `index`/`finish_reason` default rather than failing. Coverage: `spec/crig/providers/copilot_response_spec.cr`.
- [x] Lenient OpenAI Responses metadata decode (upstream #2483, #2493, #2531): each echoed response metadata key is decoded on its own so an object-shaped `top_p` reads back as `nil` without discarding the tool call or usage, a mistyped `store` drops only itself, numeric `top_p` still decodes, decoded metadata round-trips, and a streamed `response.completed` terminal keeps its usage beside an object-shaped `top_p`. Coverage: `spec/crig/providers/openai/responses_metadata_decode_spec.cr` (ported from `responses_api/tests.rs` and `responses_api/streaming/tests.rs`).
- [x] Surface in-band OpenAI-compatible SSE error envelopes (upstream #2258-B6): `OpenAICompatible.provider_response_from_compatible_sse_data` detects a provider error mid-stream — a null/empty/absent `error` is not an error, a non-empty `choices` array (live content) wins over any `error` field, while a non-empty string `error` or an object envelope is the provider's response preserving the raw body and no status — and the shared `process_compatible_sse_stream` now raises it instead of skipping it. Coverage: `spec/crig/providers/internal/openai_compatible_sse_error_spec.cr` (ported from `providers/internal/openai_chat_completions_compatible/tests.rs`).
- [x] Copilot editor-identity headers and vision gate (upstream #2632): `Copilot.default_headers` builds the full identity header set (bearer, integration id, editor/plugin/user-agent, `openai-intent`, `x-github-api-version`, `x-request-id`, `x-vscode-user-agent-library-version`, `X-Initiator`) and adds `copilot-vision-request: true` only for an image-bearing request; `request_initiator`/`request_has_vision` derive those flags; the Copilot chat/responses and streaming paths build their headers from them (previously omitting the vision gate and `X-Initiator`); `ChatApiErrorResponse#error_message` falls back to `unknown error`. Coverage: `spec/crig/providers/copilot_headers_spec.cr` (ported from `providers/copilot/tests.rs`).
- [x] Port the request-local tool-id spelling (upstream #2613, #2617): `Crig::Providers::Internal::WireIds` spells each tool call and result of a request — a provider's id as it is, an id rig issued as a request-local alias `tool-<n>`, in order of first appearance, that no provider id (or reserved handle) takes, shared by a call and its result; `get(message, content)` reads a position, and `apply(message, slots)` assigns one converted message's slots in the source tool-content order, raising `WireSlotCount` (leaving the slots unchanged) when the counts disagree. Coverage: `spec/crig/providers/internal/wire_ids_spec.cr` (ported from `providers/internal/wire_ids/tests.rs`). The `message` field is exposed as `message_index` because Crystal's `Exception#message` is the rendered message (documented divergence).
- [x] Responses input reasoning item carries text content and its signature (upstream #2269, #2532): `OpenAIReasoning` now holds the reasoning's text as `reasoning_text` `content` (omitted when empty), the summaries, the last text signature, and one opaque encrypted/redacted payload; `OpenAIReasoning.from_core` puts each text block into `content` (an empty block that only carries the signature adds no text), takes the last text signature as the item's, and keeps the summaries and first opaque payload — so a signature-only reasoning item round-trips without text. Coverage: `spec/crig/providers/openai/responses_reasoning_item_spec.cr` (ported from `responses_api/tests.rs`'s `a_signature_only_reasoning_item_round_trips_without_text` and `the_last_text_signature_is_the_items`).
- [ ] Remaining Phase 7 items (malformed streamed tool arguments — blocked on the Phase 2 wire model — and the OpenAI/ChatGPT/Copilot/OpenRouter diffs) are still pending.

### Phase 8 — Gemini caching and usage mapping (in progress)

- [x] Classify Gemini blocked prompts (upstream #2500): a `SAFETY`, `BLOCKLIST`, or `PROHIBITED_CONTENT` block is a final refusal; `OTHER` and an unknown reason travel as a retryable, code-carrying provider response; `BLOCK_REASON_UNSPECIFIED` names no block. `ProviderResponseError` gains `code`/`transient`/`refusal` and `CompletionError` gains `retryable?`/`refusal?`. Coverage: `spec/crig/providers/gemini/blocked_prompt_spec.cr` (ported first from `providers/gemini/completion/tests.rs`).
- [x] Retry a transient provider failure inside a run (upstream #2500): the agent runner re-issues a completion that ended in a retryable provider failure over the same request, up to a configurable budget (default 3), without spending a turn, re-dispatching hooks, or rewriting history. Upstream places this retry in the Bevy ECS runtime (Phase 12); Crystal implements the observable contract in `AgentRunner#call_model`. Coverage: `spec/crig/agent/provider_retry_spec.cr`.
- [x] Gemini Interactions usage mapping (upstream #2375): `InteractionUsage` carries `total_cached_tokens`, `total_thought_tokens`, and `total_tool_use_tokens`, maps thinking into output plus `reasoning_tokens` and tool use into input plus `tool_use_prompt_tokens`, and computes the total from every component. Coverage: `spec/crig/providers/gemini/interaction_usage_spec.cr`. The sibling Vertex AI reasoning-token fix is out of scope (rig-vertexai is a separate crate).
- [x] Gemini explicit cache handle at the request boundary (upstream #2375): `GenerateContentRequest#with_cached_content` requires the `cachedContents/<id>` prefix, refuses a differing existing handle, and refuses a system instruction, tools, or tool choice in typed or smuggled fields — the cache owns all three — with the function-declaration caveat on the tools conflict only; the handle serializes as `cachedContent`. Coverage: `spec/crig/providers/gemini/cached_content_request_spec.cr` (ported first from `providers/gemini/completion/cached_content_request_tests.rs`).
- [x] Gemini cached-content request types (upstream #2375): `NewCachedContent` (model/content/system instruction/tools/tool config/display name/expiry, camelCase serialization omitting unset fields), `CacheExpiry` (relative `ttl` or absolute `expireTime`, mutually exclusive, Gemini duration form), `qualify_model`, `cached_content_resource_path` (rejects retargeting ids), and the typed `CachedContent`/`CachedContentUsage` reply. Coverage: `spec/crig/providers/gemini/cached_content_spec.cr` (ported first from `providers/gemini/cached_content/tests.rs`).
- [x] Gemini `CachedContentClient` HTTP lifecycle and pagination (upstream #2375): create/get/list/expiry-update/delete over `cachedContents`, cursor-following listing that stops on absent/empty/repeated cursors and percent-encodes the cursor, handle validation before any request is built, and page/acknowledgement/resource reply classification with named-shape and decode errors. Coverage: `spec/crig/providers/gemini/cached_content_client_spec.cr`.
- [x] Cached-content status triage (upstream #2379): a non-2xx `cachedContents` reply is triaged by status, a request naming an existing handle maps 403/404 to `CacheExpired` (keeping the reply and handle name), `create` and other statuses surface a provider response, and an empty body still carries its status. Coverage: `spec/crig/providers/gemini/cached_content_status_triage_spec.cr`.
- [x] Cached-content audit fixes (upstream #2379): the listing stops at the driver's shared 1000-page ceiling (and on a repeated cursor, with warnings), and the tools-conflict message names only the fields actually set, gated on function declarations. Coverage: `spec/crig/providers/gemini/cached_content_listing_ceiling_spec.cr`, `spec/crig/providers/gemini/cached_content_request_spec.cr`.
- [ ] Automatic caching enablement and Gemini fixture specs are still pending.

### Phase 9 — Anthropic, Cohere, and remaining provider conformance (in progress)

- [x] Anthropic Claude 5.5 families (upstream #2632): add `CLAUDE_OPUS_5_5` and `CLAUDE_SONNET_5_5` (128K default, mid-conversation system support) and `rejects_forced_tool_choice?` for the models that answer a forced tool choice with a 400 (Opus 5.5, Sonnet 5.5, Fable 5.1). Coverage: `spec/crig/providers/anthropic/model_families_spec.cr`.
- [x] Wire `rejects_forced_tool_choice?` into the agent output-tool flow (upstream #2632): the model interfaces expose the capability and rig's structured-output flow drops a rejected `Required`/`Specific` force, pointing at native output when the wire composes it and otherwise keeping the output tool at `auto`; a caller's own forced choice is left alone. Coverage: `spec/crig/agent/rejects_forced_tool_choice_spec.cr`.
- [x] OpenAI GPT-6 / GPT-5.4 model families and Chat tool routing (upstream #2632): add `GPT_6_ASTRA`, `GPT_6_1_SOL`, `GPT_6_SOL`, `GPT_6_LUNA`, `GPT_5_4`, `GPT_5_4_MINI`, `GPT_5_4_NANO`, and `GPT_5_2_PRO`, and refuse a Chat Completions request with function tools on the GPT-6 models that would answer it with a 400 (gpt-6-astra/gpt-6.1-sol never take tools on Chat; gpt-6-sol/gpt-6-luna need `reasoning_effort: "none"`). Coverage: `spec/crig/providers/openai/gpt6_chat_tools_spec.cr` (ported first from `openai/wire/chat/tests.rs`). The refusal is keyed on the model id rather than an OpenAI-dialect flag (documented divergence).
- [x] OpenAI Responses URL documents without a named media type (upstream #2632): a `Url` document whose media type is absent now serializes as `input_file.file_url` instead of being refused; a URL with an unrecognized named type is still refused. Coverage: `spec/crig/providers/openai/responses_url_document_spec.cr`.
- [x] Anthropic mid-conversation system-message placement (upstream #2632): a system message Anthropic would reject in place now moves after the next user turn (deferred) instead of into top-level `system`; it stays in place after a user turn (or an assistant server-tool block) and before an assistant turn (or the end), and is hoisted only when no such slot exists. Coverage: `spec/crig/providers/anthropic/mid_conversation_placement_spec.cr` (ported from `providers/anthropic/completion/tests.rs`).
- [ ] Anthropic-compatible streaming, the Cohere/VoyageAI/Doubleword/HuggingFace/Mistral/Venice deltas, and the typesafeai provider are still pending.

### Phase 10 — Vector stores, embeddings, loaders (in progress)

- [x] Port the embedding distance rewrite (upstream #2561): 256-element chunked left-to-right summation for bit-reproducible metrics and clamping of the cosine in `angular_distance` before `acos`. Coverage: `spec/crig/embeddings/distance_spec.cr` (ported first from `embeddings/distance/tests.rs`, split out of `embeddings_spec.cr`).
- [x] Promote the shared image helpers to the public embeddings surface (upstream #2626): `image_media_type` magic-byte sniffing and `image_document` (URL-safe, unpadded SHA-256 digest; unknown formats default to `application/octet-stream`) now live on `Crig::Embeddings`, and the Cohere image-embedding model reuses them. Coverage: `spec/crig/embeddings/image_document_spec.cr` (with the in-memory store determinism port below).
- [x] Port the in-memory store determinism fixes (upstream #2561): generated `doc{n}` ids skip occupied ids in `add_documents` and the builder, and ranked results order by descending score then ascending id so equal-score cutoffs are independent of insertion/candidate order. Coverage: `spec/crig/vector_store/determinism_spec.cr` (ported first from `vector_store/in_memory_store/tests.rs`).
- [x] EPUB `StripXmlProcessor` XML-reference handling (upstream #2561): predefined/numeric/hex references resolve once, whitespace around references is preserved, CDATA stays literal with its own boundaries, markup resets adjacency, and unknown/invalid/unterminated references are errors. Coverage: `spec/crig/loaders/epub/strip_xml_spec.cr`.
- [ ] Vector-store WASM bounds, builder/request/LSH diffs, in-memory store ranking beyond determinism, and remaining embedding/loader changes are still pending.

### Phase 11 — Media modalities (in progress)

- [x] Audio- and image-generation builder `additional_params` merge and clear (upstream #2583): repeated `additional_params` calls merge key by key and `additional_params_opt(nil)` clears, matching the completion and transcription builders; default request shapes and `speed`/`width`/`height` overrides are pinned. Coverage: `spec/crig/audio_generation_spec.cr` and `spec/crig/image_generation_spec.cr` (ported first from `audio_generation/builder_tests.rs` and `image_generation/builder_tests.rs`).
- [x] Transcription builder nonemptiness (upstream #2583): `build` no longer validates data for format or nonemptiness (the v0.42 builder panicked), matching the audio/image builders; `filename(nil)` restores `"file"`, `additional_params_opt(nil)` clears, and `load_file` raises the read error. Coverage: `spec/crig/transcription_spec.cr` (ported first from `transcription/builder_tests.rs`). The Rust builder's model-free constructor is represented by the Crystal builder's `TranscriptionModel` slot (documented divergence).
- [x] OpenAI transcription usage normalization (upstream #2385): `TranscriptionUsage` decodes both billing shapes by their `type` tag — `Duration { seconds }` and `Tokens { input_tokens, input_token_details, output_tokens, total_tokens }` — while a payload matching neither (a missing count, an unknown tag, or `null`) is preserved as `Other`; `TranscriptionResponse#normalize` carries the token counts into `Crig::Completion::Usage` and leaves duration/other/absent usage empty (no invented zeros). Coverage: `spec/crig/providers/openai/transcription_usage_spec.cr` (ported from `providers/openai/transcription/tests.rs`).
- [ ] Provider-response normalization for the remaining media modalities and the remaining builder specs are still pending.

## v0.42.0 Parity Plan (historical — complete, do not start new work here)

**Target:** behavioral parity with Rig `v0.42.0` without claiming a Crystal release until the phases below and the full parity gates are green. The baseline contains 3,315 tracked upstream items (2,089 API items and 1,226 tests). Each phase is a separate red-green unit: add the focused failing Crystal spec(s), implement the smallest compatible change, then update the curated inventory rows.

| Phase | Size | Focus | Exit condition |
|-------|------|-------|----------------|
| 0 | S | Contract triage and fixtures | New/changed v0.42.0 items are grouped by owning Crystal file and all migration-sensitive wire fixtures are identified. |
| 1 | XL | Completion/message compatibility | Tagged assistant content, named/non-empty `additional_params`, `Vec`/collection migration, tool identifiers, and response identity round-trip through Crystal serialization. |
| 2 | XL | Canonical streaming model | Stream parts, opaque identities, lifecycle/accumulation rules, terminal `StreamFinal`, and raw response capture match the upstream conformance corpus. |
| 3 | L | Agent/runtime alignment | Provider-boundary response normalization, erased model construction, output-budget truncation, reasoning-delta hooks, and retry/raw-response hook behavior are covered. |
| 4 | L | Transport and error fidelity | Preserved non-success headers/bodies/request IDs, provider-response classification, and shared HTTP/SSE decode paths have regression coverage. |
| 5 | XL | Provider conformance sweep | OpenAI/Responses/xAI/OpenRouter, Anthropic, Gemini, Cohere, Mistral, Ollama, Copilot, and model-listing deltas pass provider-focused specs. |
| 6 | M | New capability surface | Venice provider, Cohere image embeddings, VoyageAI embedding options, Anthropic strict tools/cache TTLs, and loader/vector-store deltas are ported or explicitly recorded as intentional divergences. |
| 7 | M | Reconciliation and release gate | Inventory statuses and notes are curated, generated source/test manifests are current, and local plus adversarial parity suites pass. |

### Phase 0 — Contract triage and fixtures (S)

- [x] Compare `v0.41.0..v0.42.0` public API/test changes against `src/crig/`; split the work into source-file-sized issues. The exact 163-path map is in [Phase 0 triage](./v42_phase_0_triage.md).
- [x] Extract minimal Rust fixtures for the migration-sensitive cases: legacy persisted content, tagged assistant content, provider/item/call identifiers, and malformed stream lifecycles.
- [x] Establish the inventory assessment baseline: all 3,315 rows have an allowed status, and each v0.42 delta path has an evidence-bearing Phase 0 assignment in [`v42_delta_triage.tsv`](./inventory/v42_delta_triage.tsv). Per-row implementation references and intentional-divergence decisions remain the explicit Phase 7 reconciliation gate.

### Phase 1 — Completion/message compatibility (XL)

- [x] Replace any legacy untagged assistant-content wire behavior with the v0.42 tagged representation; preserve the upstream unknown-key/error policy.
- [x] Model named `additional_params` as an optional non-empty object across text, image, audio, video, and document content.
- [x] Align `ToolCall`/`ToolResult` provider call IDs and item IDs, including current-schema deserialization and the removed legacy lift.
- [x] Port completion request/response finish reasons, response identity, raw response data, and validation/reconciliation rules.
- [x] Remove or adapt `OneOrMany` compatibility paths where upstream now uses `Vec` semantics.

### Phase 2 — Canonical streaming model (XL)

- [x] Port the canonical stream grammar: decode then validate, opaque stream/part identities, explicit starts/deltas/ends, and one accumulator.
- [x] Port tool-call, text, reasoning, signature, refusal, and unknown-part lifecycle semantics, including malformed-input policy.
- [x] Surface raw provider stream payloads on the terminal result and preserve final response identity/usage fields.
- [x] Add focused Crystal equivalents of the upstream streaming-conformance cases before adapting provider streaming code.

### Phase 3 — Agent/runtime alignment (L)

- [x] Normalize completion responses at provider boundaries and retain their identity/raw metadata through agent hooks and observers.
  - [x] Response metadata now carries provider, parsed raw payload, message/response/transport IDs, usage, model, finish reason, headers, and raw body through generic and Anthropic completion boundaries, `CompletionCall`, terminal responses, and completion/stream-finish hooks. Focused coverage: `spec/crig/phase_2_response_metadata_spec.cr`.
  - [x] Preserve the canonical `StreamFinal` record through `StreamingPromptRequest` rather than replacing provider metadata with an `unknown` terminal.
- [x] Align typed/erased model construction, agent-run output-budget truncation, and the shared sequential/concurrent tool execution behavior.
  - [x] Add runtime `ModelHandle` routing: per-run default overrides, ordered
    model-selection hooks, pre-dispatch cancellation, and model snapshots for
    both blocking and runner-streaming execution.
  - [x] Erase ordinary typed completion models directly into `ModelHandle`
    without requiring providers to expose the dynamic interface.
  - [x] Clamp a zero tool-concurrency setting to the canonical sequential
    budget while retaining ordered tool-result commits.
- [x] Add reasoning-delta, retry, and raw-response hook coverage; retain existing behavior only where upstream has an explicit compatibility contract.
  - [x] Expose v0.42 `ModelTurnFinished` termination metadata (canonical content,
    raw response/identity, finish reason, and resolved output cap) and support
    tool-free repeat/feedback retries through the shared runner state machine.
  - [x] Dispatch streaming reasoning-delta hooks before yielding each fragment,
    preserving the stable correlator, provider ID, and per-part aggregate.
  - [x] Deliver normalized raw completion metadata through the dedicated
    `on_completion_response` observer on both runner execution paths.

### Phase 4 — Transport and error fidelity (L)

- [x] Preserve HTTP status, headers, body, and request ID for non-success responses at every completion, embedding, image, audio, and transcription boundary.
- [x] Align provider-response helpers and error display/classification with upstream's common error funnel.
  - [x] Add the shared provider-response funnel for all seven capability errors, including status/body helpers, request IDs, first-captured headers, empty-body handling, invalid-JSON propagation, and OpenAI-compatible embedding transport coverage.
  - [x] Preserve the declared request-ID contract through the shared completion transport, including Mistral's `mistral-correlation-id` on failed requests.
  - [x] Route direct completion and embedding HTTP failures through the shared header-preserving funnel; fixture coverage includes Mistral's non-success embedding response.
  - [x] Preserve xAI image and audio non-success status, body, and rate-limit headers through the shared media-error funnel.
  - [x] Preserve Azure, HuggingFace, Hyperbolic, and OpenRouter direct media/transcription non-success status, body, and headers through the shared capability-error funnel.
  - [x] Route the remaining direct completion streaming and embedding non-success paths through that same status/body/header funnel.
  - [x] Preserve the declared Anthropic (`request-id`) and OpenAI-family (`x-request-id`) contracts on failed completion and streaming requests, including Groq and Copilot.
- [x] Consolidate Crystal HTTP/SSE decoding only after equivalent fixture coverage protects behavior.
  - [x] Share strict OpenAI-compatible SSE framing for MiniMax, ZAI, and XiaomiMimo after adding sentinel/blank-frame coverage and preserving Xiaomi's provider-level stream fixture.

### Phase 5 — Provider conformance sweep (XL)

- [x] OpenAI Responses/chat, xAI, and OpenRouter: replay/message phase, raw responses, refusals, reasoning usage, websocket error preservation, and tool merging.
  - [x] xAI specific tool choice: emit the Responses function-selector object rather than Chat Completions syntax.
  - [x] xAI streaming request shape: set stream independently of raw additional parameters.
  - [x] xAI document placement: normalize documents after the leading system-message block without duplication.
  - [x] xAI replay messages: preserve ordered mixed user content, replay minted tool handles, and omit id-less reasoning.
  - [x] xAI model semantics: retain builder initialization and non-composing structured-output capability.
  - [x] xAI strict tools: sanitize schemas and emit strict function definitions from request and additional parameters.
  - [x] OpenRouter app metadata: retain identity and zero-to-two marketplace categories through builder configuration.
  - [x] OpenRouter completion usage: retain reasoning-token detail, fallback output totals, and sparse-wire serialization.
  - [x] OpenRouter request limits: retain caller max_tokens across unary and streaming payload construction.
  - [x] OpenRouter documents: normalize direct request documents into assembled chat messages.
  - [x] OpenRouter finish reasons: normalize documented and native terminal values while retaining unknown spellings.
  - [x] OpenRouter tool terminals: upgrade stop to tool_calls for assistant function-call output.
  - [x] OpenRouter raw metadata: retain documented choice logprobs plus provider routing and service-tier fields.
  - [x] OpenRouter top-level refusals: surface refusal-only turns without duplicating visible content and preserve tools and reasoning.
  - [x] OpenRouter truncated tools: drop malformed calls only on output-length terminals while preserving text, usage, and empty diagnostics.
  - [x] OpenRouter streaming truncation: use native max-output fallback to drop partial calls, while an explicit tool_calls terminal remains loud.
  - [x] OpenRouter prompt caching: expose the opt-in model setting, mark the first system prompt after request conversion with an ephemeral cache boundary, and retain streaming flags.
  - [x] OpenRouter generated images: normalize response images as response-only core content, preserve structured text replay around them, and reject ordinary assistant-image history.
  - [x] OpenRouter cache accounting: retain cache-hit and cache-write usage totals with sparse-response defaults.
  - [x] OpenRouter Gemini model role: normalize the gateway's role spelling into assistant content and usage.
  - [x] OpenRouter assistant replay: omit response artifacts; preserve encrypted, redacted, summary, and signed reasoning details; and normalize indexed reasoning blocks by ID and order.
  - [x] OpenRouter reasoning wire: serialize plain reasoning under the vendor key and retain id-less encrypted streaming blocks.
  - [x] OpenRouter mixed user/tool replay: split ordered user content around tool-result messages and retain provider-issued call IDs.
  - [x] OpenRouter signed tool replay: retain provider wire IDs for encrypted reasoning with minimal or absent metadata.
  - [x] OpenRouter output usage: prefer reported completion totals and fall back to total-minus-prompt accounting when absent.
  - [x] OpenAI Chat Completions top-level refusal fallback: raw text, normalized output, core replay, empty-content handling, and tool-call coexistence.
  - [x] OpenAI Chat Completions streaming refusal deltas: content precedence, null-content fallback, and empty-opening-frame handling.
  - [x] OpenAI Chat Completions tool replay: preserve ordered mixed user content, provider and minted call IDs, and array-format text/JSON result boundaries.
  - [x] OpenAI Responses terminal normalization: message/response identity, model metadata, incomplete and unknown status preservation, empty truncation diagnostics, and usage alongside hosted-tool output.
  - [x] OpenAI Responses replay and rich tool output: preserve assistant reasoning/text/function-call ordering, user/tool-result input ordering, and text, image, and JSON result boundaries.
  - [x] OpenAI Responses assistant replay identity: degrade id-less text to assistant input, drop id-less reasoning, and retain structured reasoning IDs.
  - [x] OpenAI Responses output-text extras: retain annotations and future sibling fields across generic replay while rejecting stored type/text overrides and id-less empty output.
  - [x] OpenAI Responses usage: preserve reasoning tokens and accept sparse output-token details.
  - [x] OpenAI Responses usage addition: preserve optional cache and reasoning details when partial stream records merge.
  - [x] OpenAI Responses service tiers: parse standard and priority values while preserving unknown provider values.
  - [x] OpenAI Responses top-level reasoning: distinguish provider strings from object metadata, normalize string-only turns, and accept null metadata.
  - [x] OpenAI-compatible Responses identity: retain assistant versus response IDs, accept the provider descriptor as input, and reconcile completed function calls to tool-call terminals.
  - [x] OpenAI Responses reasoning metadata: retain object-shaped future fields and nulls, suppress unsupported wire shapes, and avoid duplicate structured reasoning.
  - [x] OpenAI Responses GPT-5.6 reasoning options: retain `max` effort, `pro` mode, all context values, and vendor wire ordering.
  - [x] OpenAI Responses completed-turn integrity: reject empty output without reasoning while retaining usage beside unknown hosted output.
  - [x] OpenAI Responses output dispatch: decode each modeled wire tag to its typed output variant before retaining unknown payloads.
  - [x] OpenAI Responses unknown output replay: retain hosted payloads and value-equal fallback for absent or non-string type tags.
  - [x] OpenAI Responses reasoning output: omit empty encrypted content, preserve ciphertext, and emit absent wire optionals as nulls.
  - [x] OpenAI Responses terminal reasons: map documented terminals, leave queued work unset, and preserve provider-added reasons verbatim.
  - [x] OpenAI Responses system instructions: default leading-message lifting, all-instructions and input-message modes, client/model immutable configuration, and system-only validation.
  - [x] OpenAI Responses document inputs: retain base64 PDF filenames and native file-ID input-file references.
- [x] Anthropic: strict tools, citation payloads, cache TTL/breakpoints, stop-sequence behavior, and streamed usage accounting.
  - [x] Anthropic text citations: retain known and forward-compatible citation payloads through generic assistant content and reject malformed known types on replay.
  - [x] Anthropic strict tools: expose model opt-in, sanitize generated schemas for constrained decoding, and preserve provider-supplied tool payloads.
  - [x] Anthropic terminal response normalization: preserve legal empty end-turn/stop-sequence turns and share provider finish-reason mapping across unary and streaming paths.
  - [x] Anthropic unary usage accounting: retain cache-write totals/per-TTL details and reasoning-token breakdowns without double-counting output.
  - [x] Anthropic document metadata: preserve title, context, and citation configuration through generic conversion and wire replay.
  - [x] Anthropic streaming usage: carry message-start per-TTL cache-creation details into terminal stream usage.
  - [x] Anthropic raw cache TTL: parse top-level controls and apply their TTL to static prompt-cache breakpoints in shared request construction.
  - [x] Anthropic combined tools: assign manual prompt-cache control to the final combined provider tool.
  - [x] Anthropic automatic caching: expose typed top-level controls and reject conflicting raw TTL configuration.
  - [x] Anthropic streaming compatibility: accept body-less `message_start` frames as no-ops.
  - [x] Anthropic streaming errors: surface top-level provider error envelopes instead of skipping them as unknown events.
  - [x] Anthropic streaming request order: retain leading system messages ahead of documents and conversation turns.
  - [x] Anthropic thinking signatures: retain opening signatures and let signature deltas supersede them.
  - [x] Anthropic thinking starts: stream opening thinking text as its first reasoning delta.
  - [x] Anthropic streaming tool choice: omit tool choice when no tools are advertised.
  - [x] Anthropic streaming citation deltas: preserve citation metadata on normalized text.
  - [x] Anthropic streamed code execution: preserve provider-native result blocks for replay.
  - [x] Anthropic streaming text lifecycle: open text parts on content-block starts.
  - [x] Anthropic streaming web-search results: preserve provider-native result blocks for replay.
  - [x] Anthropic streaming server tools: accumulate provider-owned tool input and preserve it as raw metadata.
  - [x] Anthropic streaming delta validation: reject malformed known deltas while ignoring novel types.
  - [x] Anthropic streaming search citations: retain search and web-search variants, including nullable titles.
  - [x] Anthropic Opus 4.8 system history: preserve only assistant-adjacent mid-conversation system messages.
  - [x] Anthropic provider-block replay: retain raw assistant server-tool blocks in 4.8 histories.
- [x] Gemini, Cohere, Mistral, Ollama, Copilot, and model listing: port the release's recorded wire/usage/request-shape regressions with fixture-first specs.
  - [x] Cohere request tool choice: omit the field when no selection is requested.
  - [x] Cohere request tool choice: reject unsupported automatic and specific values locally.
  - [x] Cohere request tool choice: serialize supported required and none modes as API strings.
  - [x] Cohere streaming classification: skip future event tags but surface malformed known frames.
  - [x] Cohere completion normalization: retain response IDs and map documented or unknown finish reasons.
  - [x] Cohere stream terminal lifecycle: require message-end and retain a terminal with an empty delta.
  - [x] Cohere image embeddings: validate supported formats and limits before transport, with opaque stable document IDs.
  - [x] Cohere embedding dimensions: cover every live v4 and v3 model identifier.
  - [x] Cohere streaming event decoding: cover content, tool lifecycle, usage, and wire ordering.
  - [x] Shared Anthropic/Gemini pagination, Groq `/models` listing, and media non-success response metadata.
  - [x] Mira structured-response identity and finish-reason normalization.
  - [x] Mistral multimodal completion, response/usage normalization, embedding dimensions, model listing, and transcription regressions.
  - [x] Mistral raw request-finalization edge cases: refusal retagging, text flattening, fail-closed unsupported content, and idempotence.
  - [x] Mistral streaming response lifecycle and provider-native terminal usage regression.
  - [x] Gemini tool-result replay: retain literal versus JSON output types, replay provider IDs, and omit minted local IDs.
  - [x] Gemini terminals: normalize the full documented finish-reason vocabulary and preserve unknown wire values through unary and streaming parsing.
  - [x] Gemini function-call responses: retain provider correlation IDs and normalize STOP tool turns as tool_calls.
  - [x] Gemini usage metadata: accept omitted proto3 zero counts and retain provider total, cache, and reasoning accounting.
  - [x] Gemini blocked prompts: accept omitted proto3 response IDs and candidate lists before surfacing the no-candidate response error.
  - [x] Gemini response metadata: parse official logprobs fields and default omitted proto3 repeated fields.
  - [x] Gemini prompt feedback: retain forward-compatible unknown block-reason values verbatim.
  - [x] Gemini tool-protocol terminals: fail response conversion with provider finish messages.
  - [x] Gemini reasoning signatures: preserve them from response thought parts and emit them on replay.
  - [x] Gemini tool schemas: omit no-argument parameters, resolve local definitions, and preserve nullable type arrays.
  - [x] Gemini tool-result images: reject URL-backed images while retaining supported inline image replay.
  - [x] Gemini tool-result media: reject unsupported GIF, HEIC, HEIF, and SVG image types.
  - [x] Gemini mixed tool results: reject URL images regardless of neighboring content and retain literal JSON references.
  - [x] Gemini embeddings: accept proto3-omitted empty embedding value arrays.
  - [x] Copilot trusted token routing, panel/edits intent headers, typed Responses normalization, and streaming request-ID terminals.
- [x] Keep each provider's inventory entries tied to its implementation and spec files rather than marking a broad provider area complete wholesale.

### Phase 6 — New capability surface (M)

- [x] Add Venice provider completion, streaming, embeddings, image/audio generation, and transcription support with provider-isolated specs.
- [x] Add Cohere image embeddings and VoyageAI embedding request options.
- [x] Port loaders, vector-store filtering/order, and Doubleword embedding-width changes that are public behavior.
- [x] Audit unsupported ecosystems or runtime-only facilities and record any explicit intentional divergence with upstream references. No Phase 6 divergence applies; see [the capability-surface audit](./v42_phase_6_divergences.md).

### Phase 7 — Reconciliation and release gate (M)

- [x] Refresh source/test manifests and reconcile every port-inventory row with a Crystal reference or documented divergence.
- [x] Run `make format`, `make lint`, `make test`, and `./scripts/ensure_parity_plan.sh . vendor/rig/crates/rig-core rust auto 0`.
- [x] Run `./scripts/verify_parity_adversarial.sh . vendor/rig/crates/rig-core rust 'crystal spec' 'cargo test -p rig-core'`; investigate any mismatch before declaring v0.42.0 complete.
- [x] Defer Crystal release version, changelog, tag, and push until separately authorized under the repository release process.

## v0.41.0 Features (complete)

**Detailed plan**: [plans/v41.md](./v41.md)

Major refactor: rig-core split into rig-core (provider-agnostic contracts) + rig-agent (agent runtime).
Key findings from [release discussion #2225](https://github.com/0xPlaygrounds/rig/discussions/2225) and `MIGRATING.md`.

### Phase 0 — Silent behavior changes
- [x] max_turns counts exact model calls
- [x] Ollama max_tokens honored as num_predict
- [x] Multipart tool results reach providers intact
- [x] Extractor usage undercounting fix
- [x] Structured-output tools fail closed on name collision
- [x] WASM target-based — N/A (Crystal)

### Phase 1 — Foundation & inventory
- [x] UPSTREAM_COMMIT set to `68b4eabb8c9cf749ca73c917b9306e97fb0eda24`
- [x] UPSTREAM_SOURCE_PATH set for both rig-core and rig-agent
- [x] Parity inventory regenerated
- [x] MIGRATING.md annotated

### Phase 2 — Core contract changes
- [x] Non-exhaustive error types (all have `Other` wildcard variant)
- [x] Completion model/message/request updates
- [x] PortableTool, ToolOutput, simplified tool dispatch (single `call`, `ToolContext`, `DynamicTool`, `ToolSet::execute`)
- [x] Error consolidation (ToolExecutionError, ToolErrorKind, ToolResult)
- [x] HTTP client deduplication (generic via `Client(Ext, H)`)
- [x] Streaming core types match
- [x] Memory (ConversationMemory raises instead of Result)
- [x] WASM compat — N/A (Crystal)
- [x] Embeddings (Embed trait, EmbeddingCompatible module, Base64 rejection)
- [x] `json_utils` marked `@[Doc::Hidden]`
- [x] `provider_response` module marked `@[Doc::Hidden]`
- [ ] SSE helpers (227 vs 374 lines upstream)
- [ ] OneOrMany minor updates

### Phase 3 — Agent runtime alignment
- [x] Agent builder: `tools(Vec)` deprecated, `dynamic_context` preserved, provider-independent hooks
- [x] Agent's model is fixed and private (no per-call `.model()` setters)
- [x] AgentRun sans-I/O state machine preserved
- [x] Extractor routes through full hook lifecycle (via AgentRunner)
- [x] Event-specific hooks (CompletionCallAction, ToolCallAction, ToolResultAction, etc.)
- [x] Invalid-tool hooks return None to defer
- [ ] Response retry hooks (`on_retry`, #2182) — post-v0.41.0 feature
- [ ] Remove `agent.completion()` / `agent.stream_completion()` (deprecated)
- [ ] `CompletionResponseEvent` / `StreamResponseFinish` expose canonical Rig content
- [ ] Update prompt_request and streaming
- [ ] Update agent run (run.cr, run/streamed.cr)
- [ ] Update agent/completion.cr
- [ ] Update tool/rmcp.cr (213 vs 1,983 lines upstream)
- [ ] Update tool/server.cr (314 vs 1,246 lines upstream)

### Phase 4 — Provider updates
- [ ] Doubleword provider (new)
- [ ] Full GenericEmbeddingModel struct
- [ ] Anthropic code execution tool results
- [ ] Gemini image generation error handling
- [ ] MCP dependency updates

### Phase 5 — Telemetry
- [ ] Completion-parent contract (`completion_parent_span!` macro)
- [ ] Sensitive span content opt-in
- [ ] Centralize completion span lifecycle

### Phase 6 — Derive macros
- [x] `required-ness` follows parameter types
- [x] `Option` in explicit `required()` is compile error
- [x] Names in `params()`/`required()` must match actual parameters
- [x] Generated `parameters()` builds schema once (LazyLock)
- [x] Schema-type coverage specs
- [x] `Embed` derive emits fully qualified impls
- [x] Macro-generated code resolves through `Crig`
- [x] Wildcard context binding — N/A (Crystal)

### Phase 7 — Test & parity reconciliation
- [x] 50+ spec files added across modules
- [x] make format passes
- [x] make lint passes
- [x] make test passes (1641 examples, 0 failures, 0 errors, 3 pending)
- [x] Parity verification scripts run
- [x] Update rust_source_parity.tsv and rust_test_parity.tsv
- [x] Update plans/parity.md completion status

## v0.40.0 Features (completed)

**Detailed plan**: [plans/v40.md](./v40.md)

## v0.39.0 Features (previously completed)

**Detailed plan**: [plans/v39.md](./v39.md) — all 24 chunks completed (14 C + 10 R)

## Remaining Gaps

- `rust_source_parity.tsv` (2089 items) and `rust_test_parity.tsv` (1226 items) are regenerated against the v0.42.0 layout; the curated `rust_port_inventory.tsv` reconciles all 3,315 upstream items with explicit implementation or divergence evidence.
- Upstream `rig-core` test parity not yet re-verified via `cargo test` side-by-side (adversarial harness available)

## Companion Crates Ported

| Crate | Status | Crystal Location |
|-------|--------|-----------------|
| `rig-memory` | ✅ Complete | `src/crig/memory.cr`, `src/crig/memory/policies.cr` |
| `rig-vectorize` | ✅ Complete | `src/crig/vector_store/vectorize.cr` |
| Others | ⬜ (separate repos) | — |
