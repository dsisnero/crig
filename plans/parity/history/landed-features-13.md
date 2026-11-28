# Landed feature history — part 13

**Status: archived snapshot (2026-11-28).** Historical figures and next steps
are preserved as recorded; resume only from [the live roadmap](../../parity.md).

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
