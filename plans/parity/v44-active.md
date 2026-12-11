# v0.44.0 Parity Plan — phase status roll-up (IN PROGRESS)

> **Phase 15 is complete (15A–15E); Phase 16 is in progress — the ledger reconciliation landed, and the release gate is next.** The companion-crate decisions
> are now written: [v44.md Phase 15](../v44.md#the-decision-record-15a-2026-12-10)
> gives every crate in the release's inventory — 28 under `crates/` plus the three
> dev-only ones — one disposition (internal namespace, shard, conditional or
> excluded) with its upstream boundary, its stand-in and the specs that must stay
> green. Re-deriving the data against the pin corrected three port-side figures,
> the `rig-http` `ws_client` stand-in (the contract is
> `Crig::Providers::OpenAI::WebSocketConnection`; there is no `src/crig/ws_client*`)
> and `rig-vectorize`'s disposition — the port already carries it in-tree, so its
> four request-path gaps are registered in 15E.
>
> **The decision contract landed (2026-12-10)**, ahead of 15B: `rig-typesafeai`'s
> vocabulary is provider-neutral under `src/crig/decision/` and its transport
> (with the new `Jev` client) under `src/crig/providers/typesafeai/`, joined by
> the one interface every decision API answers on —
> `Crig::Decision::Source#evaluate`, implemented by the Jev service, by any
> `Crig::Eval` metric (`EvalSource`) and by a source used as a metric
> (`SourceEval`). `rig-typesafeai` was **not** excluded: that row was stale (the
> port had carried the crate since the v0.44 work) and is corrected.
> **15E landed, closing Phase 15.** The vector-store shard template is written
> (depend on `crig`, the driver and dialect are the shard's, its cells ship with
> it, in-tree only for a wire), the remaining exclusions are closed, and
> `rig-vectorize`'s four request-path gaps landed: the threshold, the filter
> validation (with upstream's `$unsupported_or` sentinel restored — the port had
> turned an OR into an empty filter), the metadata-none ids query and the
> 1,000-vector upsert batches. The store's first end-to-end cells also caught two
> latent bugs (the `Authorization` header type and an unqualified
> `generate_uuid_v4`).
>
> **15D closed as excluded.** `rig-bedrock`, `rig-vertexai` and
> `rig-gemini-grpc` are conditional on a named consumer, and the sweep found
> none: the only mentions are the catalog-only ids, the Gemini family's
> documented Vertex/gRPC policy, and the specs pinning those rows; `shard.yml`
> names only `mcp`, and the sibling checkout names none either. A consumer that
> appears re-opens its provider as a shard under 15E's template.
>
> **15C landed: the agent and memory surface.** The per-group census is in
> [v44.md](../v44.md#the-agent-and-memory-surface-15c-landed-2026-12-10): the
> agent core, the run machine, the tools, the extractor and the conformance
> helpers were already ported; the one reachable gap — the tool server's
> `ManagedToolSink` sync (`add_managed_tools`/`reconcile_managed_tools` with
> generation tokens, the liveness skip, disconnect retirement and refreshed-name
> ordering) — landed, with `ExtractorBuilder.from_agent_builder`. `bus/**`, the
> bus engine loop, the snapshot leases, the bus model labels and the CLI
> integration are excluded with their upstream paths. `rig-memory` is fully
> stood in.
>
> **15B landed: `rig-cassette`'s effect log.** `src/crig/cassette/effect_log/`
> now holds the durable half — `Log` + `Header` + `Checkpoint`, `stable_hash` and
> `canonical_local_ids`, the `Recorder` that `Serve::Recorder` was missing, and
> the `Replayer` with `RequestCheck`/`ReplayRefusals`, the header checks and the
> stream/positional/by-id replay rules. The crate's HTTP half stays the spec
> harness, its `agent`/`ecs` split is a runtime this port lacks, and its corpus
> is not vendored. `EffectRecord` gained upstream's `stream_origin`.
>
> **The deterministic model chooser landed too** (15C's first slice):
> `Crig::Routing` — routes over labeled `ModelHandle`s, keyword matching with a
> bounded edit distance, priority/specificity selection, and one `RouteDecision`
> receipt per turn — installable with `Agent#model_routing`, so an agent either
> selects normally or routes deterministically, per agent.
> Next: 15B (`rig-cassette`'s contract, not its 261 MB of fixtures), then the
> rest of 15C, 15D (the provider SDKs, conditional) and 15E (the vector-store
> shard template, the `rig-vectorize` gaps and the exclusions). The
> recommendations are in
> [companion_crate_porting.md](../companion_crate_porting.md) and the phase's
> execution record is
> [companion-scope-phase15.md](next/companion-scope-phase15.md).
>
> The decisive fact: `rig-core` depends on no companion, so "the reachable
> contract" means reachable from a consumer this port serves (the shards, the
> spec/cassette surface, a named downstream).
>
> Between phases (2026-12-10): the single-file spec crash is fixed. A virtual
> `Iterator(Relayed)#next` called from inside one of its own implementers aborted
> Crystal 1.22.3's codegen, so
> `crystal spec spec/crig/serve/completion_model_adapter_spec.cr` crashed alone
> while the suite passed. `Reply#into_stream` now returns a concrete
> `Streaming::RelayStream` whose pull is a proc built by its caller
> (`Streaming::RelayPulls`), `ObservedStream`/`LayerStream` are plain pullers, and
> the nilable-struct conditions on the path are named `.nil?` tests. The stream
> wrapper is the one divergence (documented in `reply.cr`, the ledger and
> `porting-gotchas.md`), pinned by behavior in `reply_spec` — items by identity,
> the end, and `close`. The adapter spec is re-checked cell by cell against
> `crates/rig-core/src/serve/adapters.rs`. `plans/parity.md`'s gotchas section now
> names the root cause and the fix.
>
> **Phase 14 is complete.** Feature 14F closes it: every layer from
> `ObservationTrace#from_json` down to `AdapterUsage` now reads its fields from
> their own raw tokens (`Crig::Completion::StoredObject`), so a stored trace holds
> a `u64::MAX` usage count — and its sequence position and drop count — exactly.
> `AdapterEvent` and `AdapterEnding` dispatch on a tag that may sit anywhere in
> the object. `spec/crig/observe/full_width_trace_spec.cr` pins a trace the test
> builds and one the log produced; it is red on the old chain
> (`Invalid Int64: 18446744073709551615`). Phase 14's record is
> [observe-serve-effect-phase14.md](next/observe-serve-effect-phase14.md): 14A
> the telemetry streaming rule, 14B the observe/adapter adoption (request
> secrets + the reply-header allowlist), 14C the streamed reply's origin-first
> rule, 14D the 35-case equivalence matrix and the content projections, 14E the
> full-width stored effect history, 14F this read-back. Gates: 781 lint files,
> 5,569 examples, 4,066 rows (3,809 ported / 163 divergences / 94 missing).
> Next: **Phase 15 — non-core companion crates: scope decisions**.
>
> **Phase 14 is in progress.** Feature 14E closes Phase 6's stored-history
> deferral: the effect surface no longer narrows a typed message through
> `JSON::Any`. `MemoryOp`, `MemoryOutcome`, `Outcome` and `EffectRecord` now read
> each field as its own raw token (`Crig::Completion::StoredObject`), which is how
> the core message readers already kept `UInt64` offsets; the outcome hands each
> variant a document built from those tokens (`StoredObject#without`), and the
> record reads `id`/`parent` with `to_u64` so an id past the signed range comes
> back whole. `CompletionResponse.erased_response` gained the document-string door
> (the `JSON::Any` form delegates to it), so a completion inside an outcome is not
> narrowed before the typed reader sees it. Cells:
> `spec/crig/effect/full_width_history_spec.cr` — a memory append (request door),
> a memory load (answer door), a completion outcome and a whole record, each
> asserting the adjacent `UInt64::MAX - 1`/`UInt64::MAX` endpoints survive; they
> are red on the old readers (`Invalid Int64: 18446744073709551614`). The named
> specs (`request_payloads`, `outcome_payloads`, `outcome`, `effect_record`,
> `stored_history_offsets`) stay green. Providers' own raw JSON
> (`Outcome#custom`'s payload, `CompletionResponse#raw`) stays `JSON::Any`: that
> is Phase 9's provider-integer boundary, and this slice does not claim it.
> Gates: 781 lint files, 5,567 examples, 4,066 rows. Next: **14F, the observation
> trace's full-width usage read-back**.
>
> **Phase 14 is in progress.** Feature 14D lands the telemetry equivalence
> matrix and the release's two remaining content projections. The pin's
> `equivalence_tests.rs` is a table of 35 canonical-span cases — every completion
> operation (the three deprecated variants included) × plain/streamed ×
> fresh/adopted-with-system, the ambient child, five modality spans, a modality
> span under a parent, the three operation folds plus transcription, and the span
> combinator on a native response — each stating the span's name, target, parent,
> declared fields and every recorded value. The port now pins that table as one
> JSON line per case, differing only in its target names (`crig::…`), read
> through a ported `TraceCapture` (`spec/support/trace_capture.cr`: typed JSON
> values, initial + later records, parent names, `summary`, `values_of`,
> `warnings`, `clear`) built on a `MockSubscriber` with a current-span stack
> rather than a `tracing-subscriber` layer over a registry. Content half: an
> opaque output part is `{"type":"opaque","kind":<its type>}` (`unknown` when it
> names none), and the reasoning part states its single `text` — both as the pin
> projects them. The matrix earned its keep immediately: it caught that an
> **adopted completion parent dropped the request's opted-in system
> instructions**; the builder records them now, with its own cell. Ledger: the
> equivalence row and the 21 `test_utils::TraceCapture` rows are ported (missing
> 115 -> 94; the untriaged-marker ratchet 114 -> 93). Gates: 781 lint files,
> 5,563 examples, 4,066 rows. Next: **14E, the full-width stored effect
> history**.
>
> **Phase 14 is in progress.** Feature 14C lands the serve handler's
> origin-before-first-item rule. v0.44 made a streamed reply's origin a
> first-class fact rather than a property only the writer knew: `Reply#into_stream`
> re-emits a completion answer as its origin, its events and then the response
> (a written reply already sent its origin first), the `Observe` trait gained a
> **required** `origin(origin)` that the default `stream_item` routes a kept
> `Relayed::Origin` to — so a recording observer cannot drop where a reply came
> from, which a replayed stream cut short needs — and `Recorder` gained the same
> required callback by dispatch id. The port carries all three; `StreamTap`
> already treated an origin as a non-outcome. Cells: the pin's
> `a_written_reply_names_its_origin_before_its_first_item` in
> `spec/crig/serve/writer_spec.cr`, the re-emission's origin in `reply_spec.cr`,
> the observer's `origin` in `observe_spec.cr`, and the erased-handler cell
> re-pointed to count events rather than stream items. Ledger: the last missing
> `serve/` row is closed (missing 116 -> 115; the untriaged-marker ratchet
> 115 -> 114). Gates: 781 lint files, 5,559 examples, 4,066 rows. Next: **14D,
> the telemetry equivalence matrix**.
>
> **Phase 14 is in progress.** Feature 14B lands the `observe/adapter` adoption
> and near-miss cells. Every one of the pin's eight projections was read against
> `observe/adapter.rs`; the release's only structural change there is that
> `lenient_count` left the module (the projectors now state the rule inline, as
> the port's `Crig::Observe.lenient_count` already did). Two behaviours the
> recorded corpus names were genuinely missing and are now ported.
> `Crig::Observe.request_secrets` harvests a request's own credentials — each of
> `authorization`, `x-api-key`, `api-key` and `x-goog-api-key` whole and as the
> token after its scheme, plus the URI's userinfo and query secrets, origin-form
> request targets included — and `ObservingTransport` derives every attempt's
> secrets from the request it sends, so a projector that forwards a credential
> is scrubbed without the caller passing one. `Crig::Observe.scrubbed_headers`
> keeps only a fixed ten-name allowlist of reply headers (`retry-after`,
> `request-id`, `x-request-id`, `x-goog-*`, the eight `x-ratelimit-*` forms),
> each value scrubbed, with a cookie, an authentication header and an arbitrary
> `x-*` never persisted; the reply's headers now ride as the response fact's
> analysis on success and on failure (upstream `AdapterSlot`'s
> `response_with_headers`/`fail`), and the value record keeps them. A failed
> reply also records the status it arrived under, and `AdapterAnalysis` writes
> both its fields as the pin's derived serde does (`null` where the transport
> stated nothing, so `{}` stays distinct from no header map). `AdapterUsage`'s
> reader is the pin's strict rule too: an integer token or null, a count past
> the signed range kept exact from its own token, and a string/fraction/negative
> rejected. The layers above it still read a stored trace through `JSON::Any`,
> so a full-width count cannot round-trip one yet — registered as 14F in
> `plans/v44.md` and the phase record, not claimed as a divergence. Cells:
> `spec/crig/observe/adapter_diagnostics_spec.cr`, `adapter_usage_spec.cr` (the
> strict wire form) and four new cells in
> `spec/crig/observe/observing_transport_spec.cr`. Ledger: two rows re-pointed,
> no status change; all 17 `observe/adapter/tests.rs` cells name a port cell.
> Gates: 781 lint files, 5,556 examples, 4,066 rows. Next: **14C, the serve
> handler's origin-before-first-item cell**.
>
> **Phase 14 is in progress.** Feature 14A lands the telemetry streaming rule
> (#2724): streaming is a delivery mode, not an operation. `GenAiOperation`'s
> `ChatStreaming`, `Interactions` and `InteractionsStreaming` stay pinned as
> deprecated variants that name `chat`, and `implied_streaming` reports the mode
> they meant; `SpanBuilder#streaming` states it explicitly and records
> `gen_ai.request.stream` on a fresh completion span or an adopted completion
> parent, which declares the field in its completion header beside the system
> instructions. A completion that states no mode records nothing, a modality
> span neither declares nor records it, and a parent that never declared it is
> still adopted and simply cannot carry it (tracing ignores an undeclared
> field). `Operation::Completion` is the one caller (`chat` for every
> chat-shaped operation, `.streaming(call.mode.streaming?)`), so the
> `chat_streaming` default operation and its `default_telemetry` helper are
> gone. It also pinned the completion span's exact declared-field list, which
> showed the port had been declaring `gen_ai.system_instructions` twice; that
> duplicate is gone. Cells: `spec/crig/telemetry/gen_ai_operation_spec.cr`,
> the new `spec/crig/telemetry/streaming_flag_spec.cr` (including the pinned
> adopted-parent cell) and the re-pointed `traced_spec`/`span_builder_spec`/
> `wire_model_spec`. Ledger: two missing rows closed (missing 118 -> 116; the
> triage-marker ceiling 117 -> 115). Gates: 778 lint files, 5,543 examples,
> 4,066 rows. Next: **14B, the `observe/adapter` adoption and near-miss cells**.
>
> **Phase 13 is complete.** Feature 13D retires the text `EmbeddingModel`
> adapters. Pinned v0.44 has no `EmbeddingModel` trait — an embedding is a wire
> driven by `driver::Model` — and the port now matches: the trait
> (`EmbeddingModel`/`EmbeddingModelDyn`) and the nine provider adapters
> (`Ollama`, `Cohere`, `OpenAI`, `Mistral`, `Gemini`, `Together`, `OpenRouter`,
> `Doubleword`, `VoyageAI`, plus the Azure/Copilot/Venice doors that delegated
> to OpenAI's) are gone. Every embedding-capable client answers the pinned
> `embedding(model, ndims)` door with its wire model (Azure, Copilot,
> OpenRouter, Doubleword, Venice, Mistral and VoyageAI gained it; OpenAI's
> `Client` gained it beside `CompletionsClient`'s), so
> `EmbeddingsBuilder.new(client.embedding(model))` is the one way to batch. The
> adapters' provider rules stayed in the wires that already carried them — the
> Mistral width table and `output_dimension`, the VoyageAI option set,
> OpenRouter's encoding/user and app-identity headers (now applied by its door),
> Cohere's `input_type`, the base64 refusals — and the adapter spec cells were
> re-pointed at them. The `EmbeddingsClient` mixin and the
> `embeddings`/`embeddings_with_ndims` sugar retired; the dyn builder names the
> pinned erased model (`Crig::Client::ErasedEmbeddingModel`). Cells: the
> rewritten provider blocks above, `spec/crig/client_interfaces_spec.cr`,
> `spec/crig/dyn_client_builder_spec.cr` and `SpecEmbeddingConveniences` for
> stand-in models. Ledger: four rows re-pointed, no status change. Gates: 778
> lint files, 5,533 examples, 4,066 rows. Next: **Phase 14 — observe,
> telemetry, serve and effect**; read
> [its record](next/observe-serve-effect-phase14.md), which starts with 14A, the
> telemetry streaming rule (#2724).
>
> Phase 13: feature 13C retires Cohere's image-embedding adapter. It was a
> second implementation of the image wire — its own validation, `data:` URL,
> POST and reply decode — while `Cohere::Wire::ImageEmbeddings` and the shared
> `Crig::Embeddings.validate_image`/`image_data_url` already do all of it. The
> adapter, the `Crig::Embeddings::ImageEmbeddingModel` trait it satisfied, the
> `Client#image_embedding_model` door and the fake it fed retire;
> `Client#image_embedding` (the pinned door) is the one way to embed an image,
> and the adapter spec's cells are the wire spec's. The text `EmbeddingModel`
> retirement is split out as 13D, with its nine adapters, their provider rules
> and their call sites listed in `plans/v44.md`. Cells:
> `spec/crig/providers/cohere/embedding_client_spec.cr` (the door) and
> `.../wire/image_embeddings_spec.cr` (the wire). Gates: 779 lint files,
> 5,539 examples, 4,066 rows.
>
> Phase 13: feature 13B retires the separate image-embedding reply. One
> `Crig::Embeddings::EmbeddingResponse` answers a text or an image request, so
> `Effect::EmbedOutputs`' images arm carries the same type as its texts arm,
> `Operation::ImageEmbedding` and the embedded fold speak it, and Cohere's
> `/v1/embed` image wire ends with it. `EmbeddingResponse.from_vectors` builds a
> reply from the bare vectors a wire receives (an empty document slot for the
> operation's fold to pair), and the Ollama, Cohere text/image, VoyageAI, Gemini
> and OpenAI wires use it. The rest of this phase's embeddings/loaders/listing
> path list was a test-move-only delta: every ledger row under it was read and
> none was missing. Cells:
> `spec/crig/embeddings/embedding_response_spec.cr` and the re-pointed
> `spec/crig/effect/embed_outputs_spec.cr`. Gates: 781 lint files,
> 5,546 examples, 4,066 rows. Next: **13C, retiring the
> `EmbeddingModel` adapters**.
>
> Phase 13: feature 13A opens the phase with the vector-store surface. A search
> answers named results — `VectorSearchResult(T)` (score, id, document as `T`)
> and `VectorSearchIdResult` (score, id) — through `VectorStoreIndex`, the
> retrieve adapter (which maps them onto `RetrievedDocuments`' tuple wire) and
> the `search_vector_store` tool answer; the v0.43 `VectorStoreOutput` and
> `TopNResults` retire. `VectorSearchRequestBuilder(F, Q, S)` is the pin's
> `Missing`/`Provided` typestate, so an incomplete request fails the build and
> the runtime `BuilderError` (class, kind and classification branch) is gone;
> `SamplesOutOfRange` remains the typed request error. The in-memory store keeps
> `SearchResult(score, id, document)` with the pin's ranking key, so a payload
> needs no equality, and an id callback may capture and mutate state.
> `SqlCondition` records where its constructors emitted each placeholder,
> gaining `range`, `between` and `render_placeholders`, and the ranges survive
> the document. Cells: `spec/crig/vector_store/{sql_condition,request_builder,
> payload_contract}_spec.cr` plus the re-pointed tuple cells. Ledger: 10 rows
> closed (missing 128 -> 118, ceiling 127 -> 117). Gates: 781 lint files,
> 5,544 examples. **#2693's satellite half** is recorded where it lives:
> the `crig-sqlite`/`crig-postgres` shards still answer tuples from their
> `top_n` and take up `render_placeholders`/`VectorSearchResult` in their own
> repositories. Next: **13B, the embeddings deltas and the `EmbeddingModel`
> adapter retirement**.
>
> **Phase 12 is complete.** Feature 12E closes the media constructor suites:
> the constructors are the pin's set on every content enum (`UserContent`,
> `AssistantContent`, `ToolResultContent`) with their stored shapes pinned by
> `spec/crig/completion/media_value_spec.cr`; the surviving v0.44 audio/image/
> transcription builder and provider-response cells are ported with their exact
> tables, and the cells the release moved into the shared completion and
> provider-response suites are covered by the ports those suites already have.
> Two real gaps closed: `TranscriptionRequestBuilder.from_file` is now the
> pinned associated constructor (bytes plus the path's base name, the read error
> unchanged) and replaces the port-era `#load_file` step, and its ledger row —
> which had claimed `load_file` was the port of the pin's builder constructor
> while describing the pin as a `TranscriptionRequest` constructor — was
> corrected. `NormalizeTranscriptionResponse` is absent from v0.44 and the port;
> `NormalizeImageGenerationResponse` stays registered as the decoder carrying
> it. Cells: `spec/crig/transcription_spec.cr` (the read-error cell as the pin
> states it, plus the constructor's bytes/name) and
> `spec/crig/request_builder_spec.cr`. Ledger: 4,066 rows (3,774 ported / 164
> divergences / 128 missing), ceiling 127. Gates: 781 lint files,
> 5,538 examples. Next: **Phase 13 — vector stores, embeddings and
> loaders**, beginning with the named `VectorStoreIndex` results (#2688) and the
> tightened `VectorSearchRequest` (#2683) with the relaxed in-memory bounds
> (#2645).
>
> Phase 12: feature 12D closes the tool family's shapes.
> `Crig::Tool::ToolContextError` (`Missing`, `Encode`, `Decode`, each carrying
> the slot key and the failure as `#source`) replaces `MissingToolContext` and
> the decoder's own errors: an unencodable value leaves the slot unwritten, a
> displaced value that does not decode is replaced rather than undoing the
> write, and `ToolResultContext#get` reports a slot of another shape the same
> way. `ToolContext` is a document as the pin's derived serde is
> (`{"inbound": …, "result": …}`, empty maps omitted, scopes never written),
> `DynamicTool` is built from the one tool-name type, `Crig.tool_name(T)` is the
> pin's type-level `tool_name::<T>()` (an empty `NAME` fails the build), and
> `ToolOutput#as_text`/`#render` follow the pin's `native` guard and
> content-list fallback. The v0.41 `MissingToolContext`, `MissingExtension`,
> `ToolCallExtensions` and the duplicate `ToolResultExtensions` are retired.
> Cells: `spec/crig/tool/{context,result_context,tool_name,dynamic_tool,output}_spec.cr`.
> Ledger: the decode cell drained (missing 129 -> 128, ceiling 128 -> 127) and
> three rows moved from divergence to ported; `Crig.tool_name` is recorded here
> because the inventory parser does not see generic upstream functions. Gates:
> 781 lint files, 5,537 examples, 4,066 rows (3,774 ported / 164 divergences /
> 128 missing). Next: **12E, the media constructor suites**.
>
> Phase 12: feature 12C gives every provider reply one lenient read vocabulary.
> `Crig::JSONUtils::Lenient` (`get`, `str`, `u64`, `i64`, `f64`, `bool`, `obj`,
> `arr`, `at`, `as_u64_lenient`) replaces the per-family copies in the Cohere,
> Ollama, Gemini, Anthropic and OpenAI wires (`MessagesFields` is deleted;
> `GenerateContentFields` keeps only the strict `as_u64` reader and the finish
> vocabulary), `JSONUtils.merge_params` is the one passthrough merge the request,
> audio/image/transcription and agent builders route through (key by key, not a
> deep merge, and an earlier non-object is kept), the last two hand-written JSON
> pointer walks read through `Lenient.at`, and `StringOrVecConverter` reads a
> bare object as one element and `null` as an empty list. Cells:
> `spec/crig/json_utils/{lenient,partial_object,string_or_vec,json_string_or_value}_spec.cr`
> (the ten `json_utils/tests.rs` cells plus the pinned doc example and the
> pointer cases), the no-deep-merge cell in
> `spec/crig/completion/shadowed_typed_fields_spec.cr` and the corrected
> `constructors_spec.cr` merge cell. Ledger: 11 rows closed, missing 140 -> 129,
> ceiling 139 -> 128. Gates: 779 lint files, 5,524 examples, 4,066 rows
> (3,770 ported / 129 missing).
> Next: **12D, the tool context/output/portable shapes**, then the media
> constructor suites.
>
> Phase 12: feature 12B makes `ToolName` the one tool-name type. `ToolFunction#name`,
> `ToolResult#name`, `ToolChoice#function_names` and `StreamEvent#tool_name` hold
> it beside `ToolDefinition#name`; their constructors normalize a string, so a
> decoded name is refused exactly like a built one. Internal lookups convert
> with `.to_s` once, and the wire structs keep their string fields (as the
> pin's wire structs do). Cell: `spec/crig/completion/tool_name_spec.cr` (the
> carrier set). Gates: 779 lint files, 5,512 examples, 4,066 rows unchanged
> (3,759 ported / 140 missing; ceiling 139). Next: **12C, the shared JSON
> helpers** (`json_utils/tests.rs` 10 cells + `Lenient`; `src/crig/json_utils.cr`,
> `spec/crig/json_utils_spec.cr`), then the media constructor suites.
>
> Phase 12: feature 12A lands the error vocabulary and the tool report round trip.
> `EncodeError#unsupported_option` reads a refused option back (nil when the
> failure is not a refusal), and `ToolExecutionError.from_report` rebuilds a
> failure from a report: a tool report keeps its kind, every other dispatch kind
> maps onto the tool vocabulary, the retry verdict/code/status/refusal ride
> along, and the report stays reachable (`#reported_source`); the constructor
> now presents its message to the model. Cells: `spec/crig/encode_error_spec.cr`,
> `spec/crig/tool/error_report_spec.cr`. Gates: 779 lint files, 5,511 examples,
> 4,066 rows (3,759 ported / 140 missing; ceiling 139). Next: the `ToolName`
> carriers.
>
> Phase 11: feature 11D closes the phase. The six OpenAI embedding-reply usage
> rows name the shared `OpenAIUsage` and its normalization (pinned by
> `wire/embedding_wire_spec.cr` and `chat_usage_spec.cr`), and #2663's direction
> holds: the Gemini `ContextCache` operation and its fold moved to
> `providers/gemini/cached_content/`, the driver's provider-typed local alias is
> gone, and `spec/crig/dependency_direction_spec.cr` guards that `operation/`,
> `driver/` and `wire/` never require a provider. No missing row remains in this
> phase's providers: VoyageAI/HuggingFace/Doubleword/Hyperbolic/Mira ride the
> shared embedding/rerank wires with their dialect quirks. Gates: 779 lint
> files, 5,508 examples, 4,066 rows (3,754 ported / 145 missing; ceiling 144).
> **Phase 11 is complete**; next is Phase 12.
>
> Phase 11: feature 11C retires the last Chat compatibility seams. Every
> OpenAI-compatible dialect runs its one configured wire: `MistralBody.apply`,
> `OpenRouterBody` with the prompt-caching knob (replaced by the pinned `cache`
> mapping), `BodyRewrite::{GroqCompoundTools,Hyperbolic}`, the
> Perplexity/Hyperbolic plain-text fallback, `sanitize_plain_text_history` and
> Groq's `GroqAdditionalParameters` are gone, and `flatten_text_content_parts`
> reads the pinned `text` field alone. Cells that pinned the deleted doors
> retire with them. Gates: 779 lint files, 5,506 examples, 4,066 rows (3,748
> ported / 151 missing; ceiling 150). Next: the embedding/rerank deltas and the
> dependency check.
>
> Phase 11: feature 11B closes the remaining provider surfaces. The last three
> extension cells run on their own wires (OpenRouter's typed `exclude` joins the
> mapped effort; Z.AI's `clear_thinking` and Moonshot's `keep` join the mapped
> thinking object), the four missing `PROVIDER_NAME` constants are public
> (OpenRouter, Groq, Doubleword, Hyperbolic), and the five legacy ids upstream
> dropped are gone (Mistral's 3, DeepSeek's 2) with the examples' default moved
> to `DEEPSEEK_FLASH`. Guarantee 4's registered counts are empty. Gates: 780 lint
> files, 5,526 examples, 4,066 rows (3,748 ported / 151 missing; ceiling 150).
> Next: the read-through and compatibility retirement.
>
> Phase 11: feature 11A retires Together's mirror surface. The provider keeps
> exactly upstream's 8 completion and 9 embedding constants; its client is the
> `TOGETHER` dialect on the shared `OpenAI::CompletionsClient`
> (`chat`/`completion`/`embedding`/`list_models`), and the hand-written reply and
> error DTOs are gone. The public `CompletionModel`/`EmbeddingModel` adapters are
> thin views over the wires (kept for the embeddings builder until Phase 13).
> Guarantee 4's `together/completion.cr` record is removed (all 17 constants are
> catalogued). Cells: `spec/crig/providers/together/client_spec.cr`. Gates: 780
> lint files, 5,524 examples, 4,066 rows (3,741 ported / 158 missing; ceiling
> 157). Next: the three registered extension cells, the Mistral/DeepSeek
> constants, then the read-through.
>
> Phase 10: feature 10A reconciles the non-chat embedding and model-listing
> surface. The pinned Ollama `/api/embed`/`/api/tags` and Cohere `/v1/embed`
> declarations all name their wires, and the public clients bind them
> (`Ollama::Client#embedding`/`#list_models`, `Cohere::Client#embedding`/
> `#image_embedding`) with real-HTTP cells. The Ollama reply carries the daemon's
> durations at the unsigned width. 27 rows turn `ported`; the three families of
> the phase have no non-ported row. Gates: 781 lint files, 5,519 examples, 4,066
> rows (3,741 ported / 158 missing; ceiling 157). **Phase 10 is complete**; next
> is Phase 11. The legacy `EmbeddingModel` adapters are registered in Phase 13.
>
> Phase 9: features 9D/9E close the typed provider-option and streaming cells.
> All 25 pinned `responses_api/wire/tests/provider_options.rs` cells (plus the 4
> already live) and all 19 `responses_api/streaming/tests.rs` cells are ported
> (`.../wire/provider_options_spec.cr`, `.../wire/streaming_corpus_spec.cr`).
> The Responses wire gained a delivery flag so a WebSocket session refuses a
> typed `background` by its dotted name and drops a raw one; the extras read a
> null `reasoning` field as absent; a reported `cost` reads a numeric string.
> Gates: 781 lint files, 5,511 examples, 4,066 rows (3,717 ported / 182 missing).
> **Phase 9 is complete**; next is Phase 10.
>
> Phase 9: feature 9C retires the typed provider-document cluster — the dead
> typed Responses reply decode (`CompletionResponsePayload`, `Output*`,
> `ResponsesUsage`/`Usage`, `AdditionalParameters`, `Reasoning`, `ResponseStatus`/
> `ResponseObject`, the reply-content part and their converters) is deleted,
> `ToolResultContentType` moved beside the Chat encoder that uses it, and the
> specs read the wire's own decode (`ResponsesNative.usage`, `Envelope.from_reply`,
> `decode_terminal_response`). Gates: 781 lint files, 5,468 examples, 4,066 rows
> (3,673 ported). Next: Phase 8's typed provider-option/streaming cells.
>
> Phase 9: feature 9B retires the independent Gemini media reply DTOs — the
> pinned `image_of`/`transcript_of` pair (`Wire::MediaReplies`) reads the reply
> document the provider sent and the usage from the frame's own tokens, beside
> the pinned blocked-reply cell; `GenerateContentResponse`, `ContentCandidate`,
> `Content`, `Part`/`PartKind`, `Role`/`Blob`/… and `UsageMetadata` are deleted,
> their specs re-pointed at the wire's own decode. Inventory: 3,673 ported / 167
> divergences / 226 missing; ceiling 225. Next: the typed provider-document
> cluster.
>
> Phase 9: feature 9A lands the provider JSON/Usage numeric boundary — `Usage`
> and `AdapterUsage` counters are `UInt64`, `JSONUtils.parse_full_width` keeps an
> integer past the signed range as the exact digits its wire stated,
> `lenient_u64` returns `UInt64?`, and Gemini's `usage_of` reads each counter from
> the frame's own tokens (strict `u64`, saturating sums) beside the
> Interactions/Cohere/Ollama/Anthropic readers; the huge-range citation original
> and both Gemini `usage_of` rows are ported. Inventory: 3,672 ported / 167
> divergences / 227 missing; ceiling 226. Next: Phase 9's media reply readers.
>
> Phase 8: feature 8L completes the provider dialects' option tables — every
> OpenAI-compatible dialect the port carries answers its Chat options in
> `providers/openai/options.cr` and dispatches from its own wire, OpenRouter on
> both its Chat and Responses contracts, with catalog-row reasoning checks
> (`listed_reasoning`/`catalog_effort`); the wire reads the resolved model.
> Inventory: 3,669 ported / 167 divergences / 230 missing; ceiling 226. Cells:
> `spec/crig/providers/openai/dialect_options_spec.cr` (20). Next: Phase 9 — the
> Gemini family's full-width numeric/media item.
>
> Phase 8: feature 8N (2026-12-05) adopts the agent's core item vocabulary —
> `StreamedTurnAssembler`/`StreamedTurnDriver` ingest and forward
> `Item(StreamEvent)`s, `MultiTurnStreamItem::StreamAssistantItem` carries that
> item, and the v0.43 accumulator (`StreamingCompletionResponse`,
> `RawStreamingChoice`, `StreamedAssistantContent`, the identity/parts stack,
> `PauseControl`, `StreamFinal`) is deleted. Cells cover the pinned
> hold/replay/repaired-name behavior and upstream's unknown-payload matrix.
> Examples and the CLI chatbot moved to `send_items`. 5,469 examples green.
> Next: the ten provider dialects' option tables (phases 9–11).
>
> Phase 8: feature 8M (2026-12-05) closes the checklist — the `chatgpt`/`copilot`
> auth collapse (#2667) shares one OAuth vocabulary (`providers/internal/auth.cr`
> and `auth/device.cr`: the prompt, the failure, the handler, the config dir, the
> record cache and the expiry check), with the deleted browser-WASM fork recorded
> as a divergence; `llamacpp`'s box is ticked on its 38 ported rows and its two
> specs. Inventory: 3,663 ported / 167 divergences / 236 missing; ceiling 232.
> Next: the provider dialects' mappings and the agent's item adoption.
>
> Phase 8: feature 8K (2026-12-05) lands xAI's option mapping — the catalog
> levels (no `minimal`/`max`, `none` where it can disable reasoning, a budget
> refused), automatic caching (`Short` sends nothing), the `default`/`priority`
> tiers, verbosity refused by the Responses route, `seed` unverified, and `stop`
> refused on a reasoning Grok. Chat sends `reasoning_effort`, Responses
> `reasoning.effort`. Inventory: 3,663 ported / 167 divergences / 236 missing;
> ceiling 232. Next: the provider dialects' mappings.
>
> Phase 8: feature 8J (2026-12-05) lands the family's remaining option contracts —
> Azure's dated `api-version` refusals and no `max` effort on Chat, the ChatGPT
> backend's Codex answers (effort only, a 24 hour cache honoured by sending
> nothing, `flex`/`priority` tiers, no `top_p`/`seed`/`stop`) and Copilot's
> Responses answers (no `minimal`, no `off`, a 24 hour cache, `top_p`, no
> seed/stop). `Responses#map_options` routes by contract first, then dialect.
> Inventory: 3,661 ported / 167 divergences / 238 missing; ceiling 234. Next:
> xAI's mapping.
>
> Phase 8: feature 8I (2026-12-05) lands the OpenAI dialect's option mapping
> (`providers/openai/options.cr`): the catalog reads and the id-only fallbacks,
> `reasoning` as `reasoning_effort`/`reasoning.effort` with the catalog's levels,
> `cache` by the retentions and GPT-5.6's `prompt_cache_options`, `service_tier`,
> `verbosity`, `parallel_tool_calls`, `top_p` by the sampling rule, `seed`, and
> `stop`; Responses refuses `seed`/`stop` and sends verbosity under `text`. Both
> wires ask it for the OpenAI dialect only, and `OpenAiWire#map_options` now asks
> the route's wire. The option matrix gained the OpenAI Chat and Responses rows
> and no longer lists OpenAI among the wires that refuse every option. Inventory:
> 3,660 ported / 167 divergences / 239 missing; ceiling 235. Next: the per-dialect
> mapping.
>
> Phase 8: feature 8H (2026-12-05) lands OpenAI's catalog body checks — the pinned
> `providers/openai/options.rs::{check_body,body_refusals}` and the shared
> `completion/options/merge.rs::catalog_refusals`. A request that sets no generation
> option is sent as built; otherwise `Error` refuses with the option's name and
> `Ignore` warns, dropping a field rig wrote while sending a key
> `additional_params` wrote as written. `OptionsCheck.check_body` reads the body's
> model entry (sampling off while reasoning, tools off on Chat Completions where
> reasoning cannot be, naming the effort field the fix uses) and both encoders call
> it after every merge and rewrite. Twelve cells are ported; the cells state the
> policy because the options mapping is the next slice. Inventory: 3,654 ported /
> 167 divergences / 245 missing; ceiling 241. Next: the OpenAI options mapping.
>
> Phase 8: feature 8G (2026-12-05) closes the remaining typed Responses API item.
> Its named stand-ins were retired in Phase 6C and the pinned `input`/`base`/
> `responses_request` are `ResponsesInput#items` and `ResponsesBody#build`/`#base`;
> the model and WebSocket paths build through them. The two files' last missing
> cells are ported: the provider body captured as `raw` (and re-folded to the same
> normalized reply) and the per-dialect media matrix. What the phase still owes is
> the OpenAI options/body-check corpus, registered in the Phase 8 record.
> Inventory: 3,642 ported / 167 divergences / 257 missing; ceiling 253. Next:
> OpenAI provider options and body checks.
>
> Phase 8: feature 8F (2026-12-05) closes the legacy model stream API item.
> The public wrappers already returned the native core stream (the plan's note was
> stale); the typed WebSocket parser and its chunk vocabulary — `streaming.cr`,
> `ResponseChunk`/`ItemChunk`, `ResponsesFrames.parse_chunk`, symbols the pin
> removed — are gone, and `parse_server_event` now routes through the wire's one
> classifier with the pinned raw event shape (`Response{kind, response}`,
> `Item(payload)`, `Unknown` passthrough). Two previously missing websocket cells
> are ported. The agent's own item adoption is registered in the Phase 8 record.
> Inventory: 3,640 ported / 167 divergences / 259 missing; ceiling 255. Next: the
> remaining typed Responses API.
>
> Phase 8: feature 8E (2026-12-05) adopts Copilot's stored configuration and
> wire — `CopilotConfig` (`api_key` + `base_url`, `from_auth`/`from_env`/
> `with_base_url`/`completion`, redacted stored form), `CopilotWire` (the route's
> `OpenAiWire` + conversation intent, implementing the wire protocol and stamping
> the editor envelope over the shared authentication step), a `CompletionModel`
> that holds its wire instead of rebuilding it per call, and an auth context that
> carries the exchanged `api_base`. `ChatWire`/`Responses`/`OpenAiWire` gained
> `with_api_key` for a reloaded wire. Inventory: 3,638 ported / 167 divergences /
> 261 missing; ceiling 257. Next: the legacy model stream API.
>
> Phase 8: feature 8D (2026-12-05) ports the whole Chat wire corpus — the 12
> `wire/chat/reported/tests.rs` cells (citations and reported cost, from the
> pin's recordings and hand-built frames) and the 11 remaining
> `wire/chat/tests.rs` cells (the `[DONE]` finish policy, the rebuilt streamed
> document, OpenRouter's file-id placeholder, streamed reasoning details, pi's
> call-id normalization and the malformed/unknown call policy). The pinned
> `Chat::Quirks#done_without_finish_reason` builder landed with the lenient
> gateway cells, and the v0.43 `refuse_file_ids` refusal — removed upstream in
> v0.44 — is retired with the cell that pinned it. Inventory: 3,637 ported /
> 167 divergences / 262 missing; ceiling 257. Next: the phase's registered
> deferrals, starting with Copilot configuration/wire storage.
>
> Phase 8: feature 8C (2026-12-04) retires the typed Chat request carrier —
> `ChatWire#encode` builds its body through the new `Chat::Body.build` (the
> pinned `chat.rs::base`), and `OpenAIRequestParams`/`Chat::CompletionRequest`/
> `from_converted_history`/`merge_function_tools`/`refuse_tools_on_reasoning_chat!`
> are gone with their cells migrated. The five `wire/chat/request_tests.rs`
> cells are signed off. Inventory: 3,614 ported / 167 divergences / 285 missing;
> ceiling 280. Next: 8D, the `wire/chat/{reported,tests}` corpus.
>
> Feature 8B (2026-12-04) lands the shared Chat fragment merge corpus
> (the ten `dto` rules on `Chat::Fragments.merge`) and moves the finish
> vocabulary into the compat module (`CHAT_FINISHES`/`NATIVE_FINISHES`,
> adopted by the stream decoder); the terminal document's merge helpers were
> confirmed against the pin and stay. Inventory: 3,609 ported / 167 divergences
> / 290 missing; ceiling 285. Next: 8C retires the typed Chat request carrier.
>
> Feature 8A (2026-12-04) reconciles the OpenAI family's
> configuration/auth/modality/route declarations with the port that already
> implements them (twenty ledger rows triaged), confirms the `[DONE]` quirk and
> the gateway user agent against the pin, and leaves the family's corpus
> (`wire/chat/{reported,request_tests}`, options/provider-option/streaming
> cells) with the typed Chat carrier's retirement. Inventory: 3,597 ported /
> 167 divergences / 302 missing; ceiling 297.
>
> Phase 7 is **complete** (7A–7E, 2026-12-04). 7E adds the pinned `RUN_FORMAT` 2
> run envelope (raw-token dispatch, full-width stored offsets) and the
> malformed-call dispatch policy (invalid-call hook, consecutive-malformed cap,
> never executed). Next: Phase 8 — the OpenAI family.
>
> 7D (2026-12-04) 7D gives `Crig::MultiTurnStreamItem`
> the pinned member set with a JSON door (`type` tag + camelCase members, nested
> payloads), adds `PromptResponse`/`StreamedAssistantContent` wire forms, makes
> the runner report committed calls, results and hook-rejected retries, and
> walks the four `#[non_exhaustive]` agent types in a guard spec. What remains
> is 7E: the persisted runtime envelopes and the malformed-dispatch hook policy.
>
> 7C (2026-12-04) 7C deletes the legacy
> slot/pending writer from `Turn` and its `Wire::Out` doors with the v0.43-only
> `Pending`/`Seal`/`IfMalformed` types; every decoder, the bus writer and the
> spec decoders use the one indexed protocol (`fresh_index`/`open`/`push`/
> `finish`/`restate`/`write_content`/`run`). Next: the agent stream item
> contracts, then the runtime envelopes.
>
> 7B (2026-12-04) 7B makes the bus writer fold-owned:
> `Streaming::Relayed` carries the reply's origin (applied by `RelayedStream`),
> `Reply.written(origin, ...)` sends it first, and `StreamWriter` writes through
> the indexed protocol (`run_item`/`write_content`) and finishes under its
> origin; `Turn#close_open` closes the indexed runs. Next: retire the legacy slot
> writer and its `Wire::Out` doors, then the agent stream items and runtime
> envelopes.
>
> Feature 7A (2026-12-04) makes `Streaming::Part` writer-only,
> adds `Streaming.delivered` and `parse_partial_arguments`, characterizes the
> failed partial turn, fixes a malformed websocket frame to end the session as a
> unified provider error, and ports the Responses websocket family's five
> streaming-conformance scenarios over the production session loop plus the wire
> fold. Inventory: 3,577 ported / 167 divergences / 322 missing; ceiling 317.
> Four gates and the no-codegen build pass: 791 lint files, 5,463 examples,
> 4,066 rows. Next: 7B — the origin-taking bus writer and the legacy slot API's
> retirement; then the agent stream item contracts and the runtime envelopes.
> See [the Phase 7 record](next/stream-transcript-phase7.md).

> Phase 6 is **complete** (features 6A–6D, 2026-12-04). 6C.1/6C.2 landed one
> `CallId` identity everywhere with its consumers, canonical text/reasoning/
> tool-item storage with provider items, and the retirement of
> `ReasoningContent`/`Issuer`/`SealedReasoning`/`Thoughts`, the dead typed
> converters and the typed Responses request encoder; the Responses websocket
> session now drives the native `ResponsesBody` and folds its terminal document
> through the wire, and `message_id` is gone (`Origin.response_id` is the one
> provenance). Feature 6D closed the last two checklist groups:
> `Crig::StructuredOutput` is the single output-tool policy adopted by the
> prepared request and the run, `Crig::Transcript` gained
> `not_executed`/`is_empty_assistant_turn`/`assistant_text_from_choice` (the
> extra `tool_result_for` retired), and `spec/support/history_fold.cr` plus
> `spec/crig/history_fold_spec.cr` carry the upstream whole/stream restatement
> matrix. Both global guards pass with empty pending lists.
> Inventory: 3,570 ported / 167 divergences / 329 missing; ceiling 324.
> Four gates and the no-codegen build pass: 791 lint files, 5,426 examples,
> 4,066 rows. Next: Phase 7 — register the Phase 8 typed-Chat, Phase 9
> full-width Usage/document, Phase 14 nested-history and Phase 15 SDK debt in
> their phases and start Phase 7's first chunk.

> **Status: in progress (opened 2026-11-23).** Split out of
> [`plans/parity.md`](../parity.md), which keeps the **Where we are** block
> (last landed, current focus, next up, porting gotchas, gate baseline) and the
> plan-file index. Its reference/history detail is now linked for selective
> reading; keep the entrypoint below 200 lines / 16 KB. The per-item checklist is [`plans/v44.md`](../v44.md); the
> delta record is [`plans/v44_phase_0_triage.md`](../v44_phase_0_triage.md)
> with its 369-row inventory
> [`plans/inventory/v44_delta_triage.tsv`](../inventory/v44_delta_triage.tsv).

**Upstream release:** `v0.44.0`
(`2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`, tagged 2026-10-07).
**Previous baseline:** `v0.43.0`
(`654567eb64274fca00cab86cdd32c86b9913769e`) — ported, released as `0.43.0`,
closed; do not re-open.

**Opened with:** the vendor re-pinned to v0.44.0, Phase 0's delta recorded — the
path triage (369 `rig-core` paths: 119 added, 221 modified, 27 deleted, 2
renamed, across 69 commits), its per-declaration twin (`v44_delta_symbols.tsv`,
6,097 rows) — and **the ledger re-based onto the new pin on 2026-11-23**:
**4,066 rows — 2,811 `ported`, 177 `intentional_divergence`, 1,078 `missing`**
(2,319 carried untouched, 9 moved, 1,754 v0.43 ids gone from the tree), with the
generated manifests at 2,688 API items and 1,378 tests. `make inventory` is green
and the marker ceiling in `spec/crig/ledger_triage_spec.cr` moved 0 → 1,738 (**937**
after Phases 1–4's slices) in the same commit. The
Crystal-side gates (`make format`, `make lint`, `make test`) are unaffected by
the pin, which changed only `vendor/rig`, the inventories and the docs.

**Ordering rule (the one thing that cannot slip):** TYPED_OPTIONS' `P1…P6` stack
is cumulative and is Phases 1–6 below. A provider wire ported before its stack
phase has encoded options — or a history entry, or a streamed `raw` — against a
shape that later changes, so it has to be ported twice. Land Phases 1–6 before
Phases 7–14.

## Phase status

| Phase | Focus | Status |
| --- | --- | --- |
| 0 | Delta triage, ledger re-base, regression corpus | **in progress** — the path delta (369 rows), the per-declaration drift (6,097 rows), the **ledger re-base** (4,066 rows: 2,336 ported / 177 divergences / 1,553 missing at the re-base; 3,172 / 170 / 724 today, ceiling recorded), the manifest regeneration, the **deletion triage** (all 20 deleted suites are fixture moves by #2713/#2720) and the `crystal_refs` re-points have landed; what remains is the fixture extraction (each fixture is owned by the phase that needs it) and the surviving-corpus re-read |
| 1 | Make room: `Usage.cost`, constructors, non-exhaustive enums | **landed** (six slices) — `Crig::Completion::Cost` + `Usage#cost` (`spec/crig/completion/cost_spec.cr`), the vector-search surface (#2683), the media constructors (#2685), **`ToolName` (#2689)** (`src/crig/completion/tool_name.cr`, carried by `ToolDefinition#name`), the **`#[non_exhaustive]` guard (#2735)** (`non_exhaustive_guard_spec.cr` walks every marked enum; Crystal forbids an `else` on an exhaustive case, so the compiler is the guard) and the **streamed vocabulary's own read-back (#2723)** (`StreamEvent`/`Part`/`Item` decode, the private mirror deleted). Two items left it by registration: the catalog-priced cache path → **Phase 3**, the agent half of #2723 (`MultiTurnStreamItem`) → **Phase 7** |
| 2 | Typed generation options on every completion wire | **landed** (eight slices) — `Crig::Completion::Options::{GenerationOptions, Reasoning, Effort, CacheRetention, ServiceTier, Verbosity, OnUnsupported, UnsupportedOption}` with `ProviderError.unsupported_option`/`EncodeError.unsupported` as its carrier; `OptionFields`/`Mapping`/`OptionMap` + `#fields`; the **`map_options` door** (`Options::Mapper`, an abstract def included by all nine completion wires, with a compile-time walk); `CompletionRequest#options` (on the wire only when not default); the **one merge** (`FinalBody.request_params` over `BaseInput`/`RawAt`, precedence base → options → `additional_params`); the **pre-encode check** (`Wire::Operation#prepare` + `Merge.check`); the **`option_matrix` golden** (nine wires × eight options, all `Refuse` until a provider phase maps them); and §12.1's **Anthropic automatic-caching deletion** (with a retirement spec). Two knob deletions stay open, each going with its wire's `cache` mapping: Chat `prompt_caching`/OpenRouter's caching rewrite → **Phase 11**, Anthropic's `top_level_cache_control` → **Phase 10** |
| 3 | Model catalog and connect-by-reference | **complete** — two slices landed 2026-11-24. Slice 1: `ProviderId`'s **catalog variant** (`Kind::{Registered,CatalogOnly}` over `CatalogOnly::ALL`, `ProviderId.catalog`, `#registered?`, `#served_by`, nilable `format`/`config`/`api_key_env`, `ProviderRef.registered`'s refusal). Slice 2: **the catalog itself** — `src/crig/catalog/` (`Catalog`, `Row`, `ModelSpec`, `Pricing` + its `cost`, `ReasoningSupport`, `CacheSupport`, `Modalities`, `Sampling`, `Compat`, `CatalogError`) with `models.json` copied byte for byte from the pin (1,422 rows over 26 vendors) and four specs under `spec/crig/catalog/`; 33 ledger rows drained, ceiling 1,687 → 1,654. Then slice 3 (`ModelSpec#validate` + the two `refusal` doors, and Guarantee 4's walk over every public model constant: 450 walked / 309 resolved / 141 registered) and slice 4's connect-by-reference (`ModelSelector`/`ConnectError`/`Registry.connect` and `ProviderConfig#base_url`); #2691's `rig-core` half (`AnthropicConfig.with_key`), its verify-rejection cell, the model-listing warning and the catalog-priced cost path (`Operation::Priced`) are in — the phase is complete |
| 4 | Typed provider options and reply extras | **complete** — twenty-three slices landed 2026-11-24. Slice 1: the `ProviderOptions`/`ExtensionOptions`/`OptionsError` vocabulary, `Descriptor#api`, and the provider layer in `Merge.check`/`FinalBody.request_params`/`Merge.param` (16 rows). Slice 2: the `extras-off-decode-path` guard (Guarantee 3). Slices 3–5: three real extensions with the conformance walk — Groq's (24 rows), llama.cpp's (34) and **OpenAI's** (100, the largest: the Chat and Responses sections, `OpenAiOptions`/`OpenAiShared`/`OpenAiExtras`/`Envelope`, the two route API names on its wires, and `spec/support/provider_extensions.cr`, the reusable body/recorded-reply/reserved-leaf harness). Slice 6: **OpenRouter's** (83 rows — one shared section serving both routes, `ModelFallbacks`/`EmptyFallbacks`, `ReasoningExtra`, `OpenRouterExtras`, and 37 rows pointed at the routing vocabulary the port already had in `src/crig/providers/openrouter/completion.cr`; the dead `OpenRouterExt`/`OpenRouterExtBuilder` structs retired for the name). Slice 7: **Anthropic's** (57 rows — the marker, `AnthropicOptions`/`AnthropicShared` over its one shared section, the five enums, nine more types, the seven `*_BETA` flags, the `pub(crate)` `MessagesStop` reader, `claude_spec` moved out of Phase 10 because the refusal hook reads it, the dead `AnthropicExt` retired for the name, and 19 cells; three cells registered instead of claimed — the history container and the mapped-effort merge in Phase 10, the `ReplyExtras` door in Phase 5). Ceiling 1,627 → 1,313. Slice 8: **Gemini's** (116 rows — one `GeminiOptions` over three sections, the provider-side `GenerationConfig`/`ThinkingConfig` and the raw reply views, with **eleven declarations re-pointed at the family's existing vocabulary** (`SafetySetting`, `ResponseModality`, `ImageConfig`, `CitationMetadata`/`CitationSource`, `LogprobsResult`'s candidate types and `Interactions::AgentConfig`/`ThinkingSummaries`/`SpeechConfig`/`InteractionStatus`; `HarmCategory` gained the request-only jailbreak kind and both enums the snake-case spelling, `HarmBlockThreshold` its `BLOCK_ONLY_HIGH` `to_wire`, and `ImageConfig`/`Interactions::SpeechConfig` their builders) and 32 cells; six cells registered instead of claimed, all in Phase 9 — the mapped `Reasoning` budget, the request's `temperature` in `generationConfig`, the body's `safetySettings: null`, `agent` replacing `model`, `continues_stored`, and the resume wire's refusal). Ceiling 1,313 → 1,197. Slice 9: **Xiaomi MiMo's** (6 rows — no typed request option, so the options write nothing; the extras read `annotations` on the OpenAI-format route and the stop fields on the Messages route through the `Anthropic::MessagesStop` reader upstream reuses, with the empty v0.43 `XiaomiMimoExt`/`XiaomiMimoAnthropicExt` retired and `PROVIDER_NAME` added; both cells registered in Phase 5 because they read off the response door). Ceiling 1,197 → 1,191. Slice 10: **DeepSeek's** (7 rows — extras only like MiMo's: its options write nothing, and `DeepSeekExtras` reads the two cache counters, the reasoning tokens and the fingerprint; the dead `DeepSeekExt`/`DeepSeekExtBuilder` retired, `PROVIDER_NAME` added and read by `ISSUER`, and its options cell ported while both remaining cells go to Phase 5). Ceiling 1,191 → 1,184. Slice 11: **Perplexity's** (8 rows — extras only and the richest: citations, `SearchResult`, images, follow-ups, `PerplexityCost` and the search-context size; the retired Sonar Chat API leaves it no request field, the dead `PerplexityExt` retired for the marker, `PROVIDER_NAME` added, and its read pinned against the recorded reply while both cells go to Phase 5). Ceiling 1,184 → 1,176. Slice 12: **ChatGPT's** (10 rows — one `openai.responses` section under the API its wire already states, reusing the OpenAI extension's `AccessPrograms`/`CyberAccess` and its `Envelope`/`ItemPhase` for the reply, which upstream keeps `pub(crate)` for exactly this provider; `PROVIDER_NAME` landed here too, and **both cells are whole** — this is the first extension since Groq's to drain all of its own). Ceiling 1,176 → 1,166. Slice 13: **Copilot's** (7 rows — extras only: its intent is a header, so its options write nothing and the extras carry the billing object both routes use (`CopilotUsage`/`TokenDetail`) plus the Chat route's prompt filter verdicts; all three cells go to Phase 5, two through the response door and one through a recorded stream, with their reads pinned against the same recordings). Ceiling 1,166 → 1,159. Slice 14: **xAI's** (10 rows — one shared `prompt_cache_key` both routes read, and the extras its `usage` reports: cost in 10^-10 USD ticks, sources read, server-side tool calls and their per-tool breakdown; both routes' option cells and the reserved-leaf walk over three wires are ported, the three extras cells go to Phase 5 with their reads pinned against the two Responses recordings and a built Chat reply). Ceiling 1,159 → 1,149. Slice 15: **Together AI's** (18 rows — one shared section of five top-level options (`chat_template_kwargs`, `top_k`, `min_p`, `repetition_penalty`, `safety_model`) and the reply's warnings and reasoning; `PROVIDER_NAME` landed with it, and six of its seven cells are whole). Ceiling 1,149 → 1,131. Slice 16: **Moonshot's** (16 rows — one `openai.chat` section its Messages route never reads (`thinking_keep` beside the mapped thinking type, `prompt_cache_key`), and extras that read either route, the Messages one through the shared `Anthropic::MessagesStop`; the dead `MoonshotExt` retired and `PROVIDER_NAME` added; three cells registered — the mapped-thinking one in Phase 11 with its merge half ported, the two extras ones in Phase 5). Ceiling 1,131 → 1,115. Slice 17: **Azure OpenAI's** (19 rows — one `openai.chat` section of **OpenAI's `ChatOptions` reused** plus Azure's own `data_sources`, and extras that read OpenAI's two token-detail views beside Azure's content-filter verdicts; `PROVIDER_NAME` (`azure.openai`) added, and four of its five cells whole, the last read pinned against Copilot's recording). Ceiling 1,115 → 1,096. Slice 18: **MiniMax's** (18 rows — one entry with a section per route (`reasoning_split` on `openai.chat`, the end-user id on `anthropic.messages`) and extras that read either route, the Messages one through the shared `Anthropic::MessagesStop`; `PROVIDER_NAME` added, and four of its six cells whole). Ceiling 1,096 → 1,078. Slice 19: **Z.AI's** (19 rows — one `openai.chat` section (`do_sample`, `request_id`, `user_id`, `clear_thinking` under `thinking`) its Anthropic-format Messages route never reads, extras that read either route, and `PROVIDER_NAME` (`zai`) added; five of its eight cells whole, two registered in Phase 5 and the mapped-`thinking` one in Phase 8 with their reads pinned). Ceiling 1,078 → 1,059. Slice 20: **Mistral's** (22 rows — one shared `*` section (`prompt_mode`, `safe_prompt`, `prompt_cache_key`, both penalties and `prediction`, reusing OpenAI's `Prediction` shape) plus the extras Mistral adds to `usage` (`service_tier`, `prompt_audio_seconds`, `num_cached_tokens`, `MistralPromptTokens`); `PROVIDER_NAME` added, the dead `MistralExt` retired, and seven of its nine cells whole, the two Phase 5 ones pinned against the recording upstream reads). Ceiling 1,059 → 1,037. Slice 21: **Cohere's** (27 rows — the shared `*` penalties and the native `cohere.chat` section (`citation_options.mode`, `safety_mode`, `priority`, `k`, `logprobs`), with `CitationMode`/`SafetyMode` and `CohereExtras`; `PROVIDER_NAME` added, the chat wire states `api("cohere.chat")`, and eight of its eleven cells whole — three registered in Phase 10 because each needs the Compatibility API route this build lacks). Two findings: the extras' `BilledUnits`/`Tokens`/`Logprob` are stated **inside `module Extension`**, as upstream scopes them, because the family-level `Cohere::BilledUnits` is already defined twice (the embedding reply's and the legacy chat reply's) — registered in Phase 10; and the conformance walk carries `cohere` in an explicit native-only list, because `Catalog.builtin` drops the vendor's section until Phase 11 registers the selection. Ceiling 1,037 → 1,010. Slice 22: **Venice's** (36 rows — one shared `*` section (`venice_parameters` as the block its nine parameter setters forward into, plus a top-level `prompt_cache_key`) and extras reading the echoed block and the cost; `PROVIDER_NAME` added, and **nine declaration rows re-pointed at the vocabulary the family already carried** (`WebSearchMode`, `VeniceParameters` and its setters), with the echo/citation/cost types re-pointed the same way and `Cost`'s reader widened to accept a whole number; twelve of its fourteen cells whole, the other two Phase 5's response door and streamed parity). Ceiling 1,010 → 974. Slice 23, the last extension: **Ollama's** (37 rows — the shared `keep_alive` (a kind over a duration string or seconds) and the native `ollama.chat` section (the nested `options` object of eight model parameters plus `logprobs`/`top_logprobs`), with extras reading the daemon's record fields; its `/api/chat` wire states `api("ollama.chat")`; twelve of its sixteen cells whole, three registered in Phase 10 (its `/v1` route and mapped generation options) and `raw_beats_typed` in Phase 5 (it needs the wire's `RawAt::Split`)). Ceiling 974 → 937. **Phase 4 is complete** — all twenty-one extensions are in, and §12.3's provider-setter deletions are registered in the phases that can land them (a setter may only go once its wire reads the typed option through `Merge.param`): Gemini's Interactions `previous_interaction_id`/`agent`/`agent_config` in Phase 9, the Responses `store`/`conversation` in Phase 8, Bedrock's `guardrail` and Candle's overrides in Phase 15 |
| 5 | One raw shape: the reassembler and the driver's one-step fold | **complete** — slice 1 landed 2026-11-24: the **`ReplyExtras` door** (`CompletionResponse#api`/`#raw`/`#extras`/`#extras_lossy`, with `Wire::Reply#api` from the descriptor), draining nineteen registered cells (ceiling 937 → 918) in `spec/crig/completion/reply_extras_door_spec.cr`. slice 2 landed the same day: the **document mechanism** (`Wire::Document::{Reassemble, Unreassembled, Reassembling}`, the walk over the nine completion wires, and the driver recording `opened.document || reassembler.finish` after handing every frame to it). slice 3 (also 2026-11-24) made `Reassemble` frame-typed and had **every** wire name its own reassembler, fed the reassembler from the **streamed** path too (`WireStreamed#step` + `Streamed#reply_document`), and landed the first family rebuild — **Ollama's** `Wire::ChatDocument` (7 cells), which deletes the decoder's interim `native_record`. slice 4 (2026-11-24) landed **OpenAI Responses'** document (`ResponsesDocument`: lifecycle responses, item-filled output, beside fields, whole bodies) with `ResponsesClassifier.route`/`classify` — the one shape door the decoder and the document share — 13 cells, the decoder's `writer.raw` deleted, and 16 ledger rows drained (ceiling 918 → 902). slice 5 (same day) landed **Cohere's native chat document** (`ChatDocument`: parts, plan, calls and citations by index, log probabilities, the end's reason and usage; upstream's event vocabulary classified, `Crig::JSONUtils.lenient_u64` shared) — 7 cells, 4 rows drained (ceiling 902 → 898). slice 6 landed **Anthropic's Messages document** (`MessagesDocument`: blocks by index, streamed tool input settled at the block's stop, citations, usage folded over the skeleton, a `fallback` block kept) with `MessagesEvent#fields` and `Operation::Completion.merge` — 7 cells across all five Messages dialects, 9 rows drained (ceiling 898 → 889). slice 7 landed **Gemini Interactions' document** (`InteractionsDocument`: the resource's lifecycle fields, steps rebuilt by index — text and annotation deltas extending the last item, thought summaries, `arguments_delta` settled at the step's stop — the completed resource's own steps winning, a whole frame verbatim) with `InteractionsFrame.route` as the shape-only door the document reads, and the decoder's interim native record retired — 8 cells, 8 rows drained (ceiling 889 → 881). slice 8 landed **Gemini GenerateContent's document** (`GenerateContentDocument`: candidates by index, a text run joined into one part with its signature, a bare signature joining before or after, citations appended, `promptFeedback` first, every other field last non-null) reading the chunk through `GenerateContentFrame.route` with upstream's `merge_part`, and that decoder's interim record retired too — 9 cells, 13 rows drained (ceiling 881 → 868). slice 9 landed **the OpenAI Chat document** (`ChatDocument`: choices by index, deltas folded into messages, tool calls merged by index the way the decoder tells them apart, reasoning details and list fields appended, `object` restated as the unary tag, whole frames kept as sent, bare strings with no document) on every Chat dialect, reading frames through `ChatFrameShape.route`, and that decoder's interim record retired — 15 cells plus the re-pointed terminal-record cells across thirteen providers, 15 rows drained (ceiling 868 → 853). slice 10 landed **Cohere's router** (`RoutedDocument` + `FrameShape.of`: each frame to the reassembler of the API whose shape it has, native winning once a native frame arrived) — 4 cells, 1 row drained (ceiling 853 → 852), and every document upstream has is now rebuilt. slice 11 landed **the one `raw` shape** with `test_utils/raw_parity` (`comparable`/`raw_pair`/`assert_parity` in `spec/support/raw_parity.cr`, 92 recorded pairs one cell each plus the corpus walk that fails on a turn answered both ways with no row, and the Gemini Interactions pair in the recorded grammar) — 7 rows drained (ceiling 852 → 845), and a real xAI decoder bug fixed (`response.reasoning_summary_text.done` states `text`, not `delta`). slice 12 landed **the nine streamed-extras parity cells** (each folds one turn both ways and compares the typed extras; the harness gained `extension_recorded_stream`/`extension_reply`/`extension_streamed_reply`/`extension_chat_stream`) — 9 rows drained (ceiling 845 → 836), and they caught two real bugs: the route-dispatching `OpenAiWire` named no reassembler (every reply through `OpenAIConfig#completion` had no document) and `Streamed#current_reply` dropped `Reply#api` (route-keyed extras read the wrong half). slice 13 landed **the driver's one-step fold**: the interim decoder-record channel is retired (`Out#raw`/`Shared#raw` deleted, `settle` records the reply it is handed, `WireStreamed`'s document is the transport's body else the wire's rebuild) and a streamed reply's document is recorded when it **ends** — 2 cells plus the four that pinned the retired channel re-pointed, 2 rows drained (ceiling 836 → 834), and `a_malformed_tool_input_is_kept_with_its_raw_text` re-registered in Phase 6 (it needs `ToolFunction#invalid_arguments`). slice 14 landed **the serde wall** (7 specs, 128 justified patterns covering raw and typed JSON reads; malformed and stale entries fail) — 3 upstream scanner cells re-pointed from divergence to ported, 5 other driver-adoption guard cells corrected to missing; the four Rust-only module/cfg lexical cells remain documented divergences. slice 15 landed **the triage/WARN guards** (`spec/support/driver_adoption.cr`, nine specs, separate classify/serde scopes, foreign adapters scanned, whole WARN invocations inspected with Crystal's syntax parser plus a conservative macro fallback) — 5 rows drained, missing 839 → 834, untriaged ceiling unchanged at 834. slice 16 landed **the out-of-tree decoder's two original cells** (vendor frame type, public writer, interleaved calls with late ids, exact vendor document on both paths), with the document assertion red before attaching the reassembler; 1 row drained, 2 adoption rows explicitly triaged into Phase 6 because they require its absent Origin/replay APIs (still missing), ceiling 834 → 831. slice 17 landed **Ollama's split raw placement** (actual wire on FinalBody, the upstream precedence cell plus five native-body/reuse specs, and shared-merge JSON ownership fixes) — 4 rows drained, ceiling 831 → 827. The legacy request builder's retirement is registered in Phase 10. slice 18 **completed the reconciliation** (2026-11-26): original 57 rows plus 1 differently-worded Copilot stream-extras row. One final-value test proven; Copilot's recorded stream exposed a missing serde(default) zero for reasoning_tokens, fixed before its original filter assertion passed; 20 real gaps registered in Phase 6 and 36 in Phase 7, each with exact upstream IDs, stand-ins/specs and findings in `plans/inventory/v44_phase5_reconciliation.tsv`. The 56 gaps remain missing; ceiling 827 → 769, missing 829 → 827. **Phase 5 complete**, with its remaining behavior explicitly registered in its prerequisite-owning phases |
| 6 | History replay, native provenance and citations | **complete (2026-12-04)** — native values/lifecycle, the shared target-aware history adapter and identity-keyed `WireIds` (slices 1–3), preparation/provenance (4), every adopted Chat/Messages/Gemini wire (5–36), native public streams and history (6A), provider-native round trips (6B.1–6B.5), canonical storage/identity and the typed Responses encoder retirement (6C.1–6C.2), and the structured-output/transcript/history-restatement helper groups (6D). All 35 `history_tests.rs` cells are ported, all 20 `phase = 6` reconciliation rows are `ported`, and both global guards pass with empty pending lists. Registered debt moves on phase by phase: OpenAI typed Chat (8), full-width Usage/document readers incl. both Gemini `usage_of` (9), nested effect history (14), companion SDKs (15) |
| 7 | Streamed tool-argument deltas and the stream/transcript surface | **complete (2026-12-04)** — 7A stream/transcript contract, 7B origin-taking bus writer, 7C legacy slot retirement, 7D agent stream items with JSON door and non-exhaustive guards, 7E run envelope and malformed dispatch. Phase 8 (OpenAI family) opens next |
| 8 | OpenAI family | **complete** — 8A reconciled the config/auth/modality/route surface, 8B the shared Chat merge/finish vocabulary, 8C retired the typed Chat request carrier with its request corpus, 8D ported the whole Chat wire corpus (both pinned test files) and retired the file-id refusal the pin removed, 8E adopted Copilot's stored configuration/wire, 8F retired the typed WebSocket parser onto the wire's classifier, 8G closed the typed Responses API with the raw-capture and media-matrix cells, 8H landed the catalog body checks, 8I the OpenAI dialect's option mapping, 8J Azure's, the ChatGPT backend's and Copilot's, 8K xAI's, 8L every dialect's option table (llama.cpp, DeepSeek, MiMo, Mira at the first slice; then OpenRouter on both routes, Mistral, Groq, Together, Venice, Moonshot, Z.AI, Perplexity and MiniMax), 8M the auth collapse and the checklist close-out, 8N the agent's `Item(StreamEvent)` adoption (the v0.43 accumulator retired). Its one registered deferral, the typed provider-option/streaming cells, closed in Phase 9 (9D/9E) |
| 9 | Gemini family | **complete** — GenerateContent and Interactions native public/options/reader retirement complete in 6B.4/6B.5; 9A closed the full-width JSON/Usage numeric boundary; 9B retired the typed media reply DTOs for the raw `image_of`/`transcript_of` readers; 9C retired the typed OpenAI provider-document cluster; 9D/9E ported every typed provider-option and streaming cell. Vertex/routed consumers remain Phase 15 |
| 10 | Anthropic, Cohere and Ollama | **complete** — Anthropic Messages/options/modality/streamed document in 6B.3/9C, Cohere Chat in 6B.1, Ollama Chat in 6B.2, and 10A closed the independent non-chat embedding/model-listing surface with the public clients. No non-ported ledger row; the legacy embedding adapters are Phase 13 work |
| 11 | Remaining providers and the OpenAI-compatible read-through | **complete** — 11A retired Together's mirror surface; 11B closed the last extension cells, provider-name constants and legacy model ids (Guarantee 4's counts are empty); 11C retired the last Chat compatibility seams (legacy rewrites, the OpenRouter prompt-caching knob, the Groq typed params); 11D reconciled the embedding-reply usage rows and moved `ContextCache` with a dependency-direction guard |
| 12 | Tools, media contents, errors and JSON utilities | **complete** — `Tool::Result` and the error vocabulary (12A), the `ToolName` carriers (12B), the shared JSON helpers (12C), the tool context/output shapes (12D) and the media constructor suites (12E) |
| 13 | Vector stores, embeddings and loaders | **complete** — 13A the named search results (#2688), the typestate `VectorSearchRequest` (#2683), the relaxed in-memory payload bounds (#2645) and `SqlCondition`'s placeholders (#2693, port half); 13B one embedding reply plus the embeddings/loaders/listing verification; 13C Cohere's image-embedding adapter retired; 13D the text `EmbeddingModel` adapters retired onto `driver::Model` with the pinned `embedding(model, ndims)` door on every client. #2693's satellite half lives in the `crig-sqlite`/`crig-postgres` repositories |
| 14 | Observe, telemetry, serve and effect | **complete (2026-12-10)** — 14A the telemetry streaming rule, 14B the observe/adapter adoption, 14C the origin-first reply, 14D the equivalence matrix, 14E full-width effect history, 14F the trace read-back; record: [observe-serve-effect-phase14.md](next/observe-serve-effect-phase14.md) |
| 15 | Non-core companion crates: scope decisions | **complete (2026-12-10)** — 15A the decision record, 15B `rig-cassette`'s effect log, 15C the agent/memory census plus the managed sink sync, 15D the provider SDKs closed as excluded, 15E the shard template and the `rig-vectorize` gaps, plus the decision contract and the routed agent |
| 16 | Corpus, inventory reconciliation and release gate | **in progress** — the reconciliation landed (4,066 rows: 3,897 ported / 169 divergences / **0 missing**; untriaged markers 93 → 0, with 21 API gaps closed and their cells); the release gate (both parity scripts, `shard.yml` 0.44.0, CHANGELOG, tag) is next |

## Exit conditions

1. Every `plans/v44.md` item is checked, or its behavior is registered in the
   phase that owes it (**Deferred into this phase**, with the upstream
   reference, the standing-in file and the spec that must stay green).
2. `plans/inventory/rust_port_inventory.tsv` is re-based on the v0.44.0 pin —
   no row names a symbol the tree lacks, every `crystal_refs` file exists, and
   the three source-guard specs from Phases 2 and 4 (options mapping, options
   precedence, extras off the decode path) plus Phase 3's catalog guard are
   green. The 937 `missing` rows are the drain: each leaves the bucket by
   naming the cell that covers it or the gap and its phase, and the marker
   ceiling in `spec/crig/ledger_triage_spec.cr` reaches 0 by the release gate.
3. `make format`, `make lint`, `make test`, `make inventory`,
   `scripts/ensure_parity_plan.sh` and `scripts/verify_parity_adversarial.sh`
   are green against `crates/rig-core` at
   `2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`.
4. `shard.yml` says `0.44.0`, `CHANGELOG.md` records the port, and `v0.44.0` is
   tagged — in that order, in the closing commit.

## Registered divergences (candidates, decided when the phase lands)

These are the Rust devices this release leans on that Crystal cannot restate.
Each becomes an `intentional_divergence` row only with its rationale, not by
default:

- `#[non_exhaustive]` (#2735) — no attribute, and no refusal arm either: an
  exhaustive `case … in` rejects an `else` and fails to compile when a member is
  added, so growth breaks every consumer instead of being non-breaking for a
  downstream wildcard. Guard: the exhaustive cases plus the member walk in
  `spec/crig/completion/non_exhaustive_guard_spec.cr` (Phase 1).
- `PartialEq<ToolName> for str` (#2689) — `String#==` resolves before any type
  can answer for it, so the port compares name-first (`name == "add"`) instead of
  reopening `String` (Phase 1).
- `ToolName::new_unchecked`'s `debug_assert` (#2689) — Crystal has no debug-only
  build, so a caller-proven name pays the same one `empty?` check (Phase 12).
- "no default implementation" for `map_options` — `E0046` upstream; an
  `abstract def` plus a conformance walk in the port (Phase 2).
- `FinalBody`'s private field as the only request-bytes door — an immutable
  value with one door plus a source-guard spec (Phase 2).
- Module-visibility isolation of `providers::*::extension` — a source-guard spec
  (Phase 4).
- `VerifyClient`/`VerifyClientDyn` (`src/crig/client/verify.cr`) — upstream
  deleted `src/client/verify.rs` in v0.44.0 and kept only the `operation::Verify`
  operation. The port keeps the capability traits as its ergonomic door (a host
  holding a client verifies without naming a wire) and records that as the
  divergence; the client layer they belong to is Phase 12's to reshape
  (Phase 3, decided 2026-11-24).
- `pub(crate)`/`pub(super)` visibility in the catalog — Crystal has no crate-wide
  visibility, so `CatalogOnly`, `ProviderId#served_by`, `Catalog::Row`,
  `Catalog#find_vendor` and the module-level `lookup`/`lookup_snapshot`/
  `reads_images_or`/`split_reference`/`vendor_of`/`undated` are public where
  upstream keeps them internal. The observable behavior is unchanged: they are
  the doors the port's own wires will call, and the type is data (Phase 3).
- `Emit = Free` keeping `raw` away from a completion decoder — the writer is the
  only owner of `raw` (Phase 5).
- The wasm auth forks (`chatgpt`/`copilot`) — deleted upstream, not portable
  (Phase 8).
