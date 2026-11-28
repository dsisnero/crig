# Landed feature history — part 14

**Status: archived snapshot (2026-11-28).** Historical figures and next steps
are preserved as recorded; resume only from [the live roadmap](../../parity.md).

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
