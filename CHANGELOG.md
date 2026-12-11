## v0.44.0 (2026-12-11)

### Added
- **Typed generation options** — `Crig::Completion::Options::{GenerationOptions,
  OnUnsupported, CacheRetention, ServiceTier, Verbosity, Reasoning}`, the
  base/options/raw body layers (`FinalBody`, `OptionFields`, `OptionMap`,
  `RawAt`, `Mapping`), the body rewrites, and the per-wire mapping table: a
  request states its options once and each provider encodes what it supports,
  refusing (or ignoring) the rest under the request's policy.
- **Typed provider options and reply extras** — `ProviderExtension`,
  `ReplyExtras`, `ProviderOptions`/`ExtensionOptions`, and one typed extension
  per provider family (OpenAI, Anthropic, Gemini, Cohere, Ollama, Groq,
  Mistral, Together, Venice, Moonshot, Z.AI, Perplexity, MiniMax, Azure,
  Copilot, ChatGPT, xAI, DeepSeek, MiMo, llama.cpp, OpenRouter, Mira).
- **Native history and provenance** — canonical storage/identity, the
  target-aware history adapter, `WireIds`, per-wire native round trips
  (OpenAI Chat/Responses, Anthropic Messages, Cohere, Gemini GenerateContent and
  Interactions, Ollama), and the structured-output/transcript helpers.
- **The effect log** — `Crig::Cassette::EffectLog` (`Log`, `Header`,
  `Checkpoint`, `stable_hash`, `canonical_local_ids`, the `Recorder` that
  `Serve::Recorder` was missing, and the `Replayer` with its verify rules),
  plus `EffectRecord#stream_origin`.
- **The decision contract** — `Crig::Decision` (typed questions, answers with
  their distributions, `Query`, the validators, `Source`) with
  `Typesafeai::Jev`, `Decision::EvalSource` and `Decision::SourceEval` as its
  implementations.
- **Routed agents** — `Crig::Routing` (routes over labeled model handles,
  keyword matching with a bounded edit distance, a per-turn `RouteDecision`
  receipt) installed with `Agent#model_routing`, beside the normal selection.
- **The tool server's managed sink sync** — `add_managed_tools`/
  `reconcile_managed_tools` with generation tokens, the liveness skip,
  disconnect retirement and refreshed-name ordering, and
  `ExtractorBuilder.from_agent_builder`.
- **Full-width numeric readers** — `StoredObject` keeps each field's raw token
  through the effect and observation surfaces, so a `UInt64` usage count, offset
  or id survives a stored record unchanged.
- **Parity gate** — the curated ledger re-based onto rig-core v0.44.0
  (4,066 rows: 3,897 ported / 169 documented divergences / 0 missing), with the
  source (2,688 API items) and test (1,378 tests) manifests and both parity
  scripts green against the pin.

### Changed
- **The Gemini family** — GenerateContent and Interactions read through one
  wire model with native options, cached content and the recovering caching
  transport.
- **The embedding surface** — one embedding reply, the loaders and listing
  verification, and the text `EmbeddingModel` adapters retired onto
  `Driver::Model`.
- **Observe and serve** — the adapter projections, the origin-first streamed
  reply, the equivalence matrix, and the full-width trace read-back.
- **`rig-typesafeai`** — its question vocabulary is provider-neutral under
  `src/crig/decision/` and its transport under
  `src/crig/providers/typesafeai/`, with the `Jev` client facade.

### Fixed
- **A streamed reply's identity** — recorded before its first item (`Origin`),
  so a replay cut short still knows where it came from.
- **`rig-vectorize`'s request path** — the threshold filter, filter validation
  (with upstream's `$unsupported_or` sentinel restored), the metadata-none ids
  query, and the 1,000-vector upsert batches; the first end-to-end cells also
  fixed a wrong `Authorization` header type and an unqualified UUID call.
- **Copilot's catalogue** — `CopilotConfig#models` builds Copilot's own
  `GET /models` wire (the `capabilities.type` catalogue with the editor
  envelope) instead of the OpenAI listing.

## v0.43.0 (2026-11-21)

### Added
- **`Wire` model** — one typed decoder and one fold per endpoint, with the
  transport separated from decoding: `Crig::Wire::{Wire, Decoder, Out, Fold,
  Encoded, Body, Descriptor, Capabilities, Flow, Reply, Secret}`, the frame
  classifier, `Driver::Model` (`call`/`stream`), `Driver::HttpTransport`, and
  the bundled `HttpClient::Native`.
- **Route-dispatching OpenAI completion wire** — `Wire::OpenAiWire` over the
  Chat Completions / Responses choice, `Wire::OpenAiEvent`/`OpenAiDecoder`, and
  the dialect hooks (`DialectHooks`, `CompletionEnvelope`, `ModalityEnvelope`)
  in `Quirks#hooks`. `OpenAIConfig#completion` selects the route from the
  configuration, the dialect's `model_route` hook and the model; per-route
  options are reachable through the one wire.
- **Gemini wire family** — `GenerateContent` (unary and stream), embeddings,
  the `cachedContents` cache surface with the wrapping `Caching` transport and
  `Model#caching(&book)`, and the Interactions wire (step protocol, decoder,
  resume).
- **Effect bus and serve layer** — the key grammar and row algebra, delivery
  vocabulary, `Outcome`, `EffectKind`, `EffectRecord`, the descriptor serde, the
  observation log and adapter, `Driver::DynModel`/`ErasedModel`, `Serve`/
  `Handler`/`ErasedHandler`, layers and scopes, the model/tool/memory/retrieve
  adapters, and the completion writer (`serve_inline`, `Reply.written`).
- **Provider wire coverage** — OpenAI-compatible family (Chat and Responses,
  dialects as data, Copilot's hooks), Anthropic Messages, Cohere, Gemini,
  VoyageAI reranking, Ollama, and the media wires (transcription, images,
  speech) with their stamped responses and spans.
- **Parity gate** — a curated ledger over the pinned tree
  (`plans/inventory/rust_port_inventory.tsv`), regenerated source and test
  manifests, ledger guards (evidence refs, boilerplate, triage markers), the
  upstream test corpus adopted as focused specs, and
  `scripts/ensure_parity_plan.sh` / `scripts/verify_parity_adversarial.sh`
  green against `rig-core` v0.43.0.

### Changed
- **Provider clients** build their requests from storable configurations and
  wires rather than inline request code; credentials are held as
  `Wire::Secret` and never rendered or serialized.
- **Errors** are the unified `ProviderError`/`ErrorKind`/`ErrorReport`, with
  `EncodeError` on every encode path and redaction on every surface that has a
  wire.
- **Streaming** is a typed event sequence folded into the writer, with
  reasoning provenance, pending tool-call assembly, and relayed completion
  streams.

### Fixed
- **Layer stream truncation** — a streamed reply that ends without a terminal
  record reports `stream_truncated()` once and then ends (upstream's `.fuse()`),
  instead of ending silently and re-deciding on a later read.
- **OpenAI Responses replay** — preserves mixed input order, assistant
  identities, document file IDs and base64-PDF filenames.
- **Websocket sessions** — a peer's frame is buffered when it arrives with no
  read pending, so a scripted or slow peer cannot lose it to a rendezvous
  channel.

## v0.42.0 (2026-10-02)

### Added
- **Venice provider** — native client, completion, streaming, embeddings, image generation, audio generation, and transcription models, registered with the default provider set.
- **VoyageAI reranking** — request options, reranking model, response decoding, and provider error handling aligned with Rig v0.42.
- **Cohere image embeddings** — Embed v3 image inputs and dimensions are supported alongside the existing text embedding surface.
- **v0.42 parity inventory** — all 3,315 tracked Rig items have implementation or explicit divergence evidence.

### Changed
- **Provider conformance** — OpenAI Responses, OpenRouter, Anthropic, Gemini, Cohere, Mistral, Together, and compatible-provider request and streaming behavior now match the pinned Rig v0.42 baseline.
- **Completion and streaming compatibility** — preserves response identities, reasoning metadata, usage details, stream lifecycle information, and raw provider payloads through the shared model interfaces.
- **Transport errors** — direct provider failures retain HTTP status, request IDs, headers, and response bodies for callers.

### Fixed
- **OpenAI Responses replay** — preserves mixed input order, assistant identities, document file IDs and base64-PDF filenames.
- **Tool-choice encoding** — provider-specific specific-tool and required-tool constraints are validated and serialized according to upstream capability rules.

## v0.39.1 (2026-07-31)

### Added
- **Doubleword provider** — OpenAI-compatible realtime tier (`src/crig/providers/doubleword/`): `client.cr`, `completion.cr`, `embedding.cr`, and model constants; registered in `DefaultProviders`. Completions reuse `OpenAI::Chat` types; embeddings route through the shared `EmbeddingCompatible` transport.
- **Shared embedding transport** — `EmbeddingCompatible` now surfaces provider-reported usage via `parse_response_with_usage` (with `requires_usage`/`MissingUsage` semantics), validates unsupported parameters (`encoding_format`/`user`), and accepts wire-level encoding strings; OpenRouter `EmbeddingModel` delegates to it so `embed_texts_with_usage` reports real usage.
- **Gemini image generation** — `src/crig/providers/gemini/image_generation.cr`: request body matches upstream (`responseModalities: ["IMAGE"]`, deep-merged `additional_params`), and non-success / 2xx error envelopes preserve status+body via `ImageGenerationError.from_http_response` (#2147).
- **`Agent#into_tool`** — upstream `Agent::into_tool -> DynamicTool` (agent name or `agent_tool` default), with inbound `ToolContext` propagation into the sub-agent (`ToolContext#inbound_only`, `AgentRunner#tool_context`, `PromptRequest#tool_context`); `AgentBuilder#tool(Agent)`/`tools(Array(Agent))` route through it.
- **`OneOrMany#from_iter_optional`** — returns `nil` for empty input, preserving first/rest split otherwise (upstream `from_iter_optional`).
- **`AgentRun` accessors** — `usage`, `is_done`, `response`, `cancel_error(reason)`, `pending_invalid_tool_call` (upstream `AgentRun`).
- **Streaming hook observations** — `StepEvent.text_delta`/`tool_call_delta` factories and `on_text_delta`/`on_tool_call_delta`/`on_stream_response_finish` hooks (backward-compatible via `on_observation`); `on_text_delta` dispatched in the streaming path.
- **Per-request builder overrides** — `preamble`, `temperature`, `max_tokens`, `tool_choice`, `additional_params` and their `without_*` clearing variants on `AgentRunner`, `PromptRequest`, and `TypedPromptRequest` (matching upstream `forward_prompt_setters!`).
- **MCP tool timeout** — `DEFAULT_MCP_TOOL_TIMEOUT = 300s`, `McpTool#with_timeout`, and a `select`+`timeout` race in `call_async` resolving to a `ToolError` on elapse instead of blocking forever (#1914).
- **`AgentRun` streamed turn support** — `record_streamed_completion_call`, `streamed_turn` on `AgentRun`; direct transition to `ExecutingTools` or `Done` from a streamed turn.
- **`composes_native_output_with_tools?`** — trait method on `CompletionModel`; OpenAI and Anthropic override to `true`.
- **`from_http_response` across all 17 providers** — HTTP error paths preserve `provider_response_status`/`provider_response_body` for inspection.
- **`force_tool_first_turn` example** — hook-based `ToolChoice::Required` patch gated on turn index.
- **`Crig::VERSION` generated from `shard.yml`** — compile-time macro reads `shard.yml` version as the single source of truth.

### Changed
- **Agent runner aligned with upstream v0.41.0** — removed deprecated `Agent#completion`/`Agent#stream_completion` and the Crystal-only `StreamingCompletion` trait; `Agent` keeps `StreamingPrompt`/`StreamingChat` only. `StreamingPromptRequest` builds via a documented `build_completion_request` helper. Seeded `Agent#static_context` into `AgentRunner` (static context previously never reached the runner path).
- **Spec organization** — split the monolithic `spec/crig_spec.cr` into ~45 per-type spec files mirroring `src/` paths; shared fakes consolidated into `spec/support/`. Full suite: 1403 examples, 0 failures (3 pre-existing pending).
- **Tool metadata API** — flattened: `ToolDyn#definition(prompt)` replaced with `ToolDyn#description` + `ToolDyn#parameters`; `Crig.tool_definition(tool)` uses the registered name as source of truth.
- **`DynamicTool` declares `include ToolDyn`** — `ToolSet#add_tool`/`ToolServer#tool` accept it directly.
- **`ToolServerHandle#execute`** — clears, dispatches, and publishes per-dispatch `ToolContext` result metadata (upstream `ToolServerHandle::execute`); `ToolServer#call_tool` accepts an optional context.
- **SSE retry cycle** — `GenericEventSource` starts a fresh retry cycle on mid-stream transport errors (upstream `SourceState::Open`), so `max_retries` isn't exhausted prematurely.
- **ChatGPT error handling** — non-2xx Responses API errors use `from_http_response` preserving HTTP status and body.
- **Old `PromptHook` types removed** — `PromptHook`, `HookAction`, `ToolCallHookAction`, `InvalidToolCallResolution`, `PromptHookAdapter`; `AgentHook` with `on_event(ctx, event) -> Flow` is the only hook interface.
- **`http_client` retry cleanup** — removed `Constant`/`Never` retry policies and `with_retry_policy` factory matching upstream removal.
- **ProviderResponseError helpers on all 7 error types** — `CompletionError`, `EmbeddingError`, `TranscriptionError`, `VerifyError`, `ImageGenerationError`, `AudioGenerationError` include `ProviderResponseHelpers`.
- **Telemetry** — `record_model_input`/`record_model_output` removed from `SpanCombinator`.
- **Extractor** — removed `ExtractorSubmitTool`; extraction routes through the runner's `output_tool` + `ignore_unhandled_invalid_tool_calls` mechanism.
- **Pinned upstream** — `a551c4c5c5df5d26b07111c722cc26ffb2777561` (upstream v0.40.0), targeting v0.41.0 parity.
- **Parity inventory** — `rust_source_parity.tsv` tracks 2,368 API items; `rust_test_parity.tsv` tracks 903 test equivalents.
- Bumped `mcp` dependency to **v0.5.6**.

### Removed
- **Galadriel provider** — marked for removal (upstream `#695490d`); still present pending final cleanup.
- **`McpClientDispatcher`** — no longer needed; `mcp` 0.5.2 guarantees fiber-safe concurrent `call_tool`.

## v0.39.0 (2026-06-23)

### Added
- **Async prompt request APIs** — `send_async` on `PromptRequest`, `TypedPromptRequest`, and the streaming prompt request
  - returns `Channel(Crig::Concurrency::Result(T))`, matching existing `*_async` conventions (e.g. `list_models_async`)
  - keeps the synchronous `send` API intact while exposing native channel-based async boundaries
  - focused specs in `spec/prompt_request_async_spec.cr`

### Changed
- Bumped `mcp` dependency to **v0.3.0** — async tool handlers, concurrent request handling with inflight tracking, and request cancellation propagation

## v0.38.10 (2026-06-10)

### Fixed
- System role exhaustive cases in OpenRouter, Perplexity, OpenAI
- Tool validation skips when no static tools (runtime server compat)
- TypedPromptResponse deserialization fixture
- TemplateCompactor summary tests use System role
- json_schema spec field names match Calc tool

## v0.38.9 (2026-06-10)

### Fixed
- ToolChoice predicate methods (auto?, none?, required?, specific?)
- Content.to_json exhaustive case for server_tool_use / web_search_tool_result
- from_core_message System role handling in Cohere, DeepSeek, OpenAI
- Anthropic module method qualification

## v0.38.8 (2026-06-10)

### Changed
- Merged perf branch into main; all tags now on main
- Cleaned stray spec file

## v0.38.7 (2026-06-10)

### Changed
- **rig_tool** documented with examples, optional types spec
- README.md: new "Defining tools" section

## v0.38.6 (2026-06-10)

### Changed
- **rig_tool** uses json-schema shard for automatic schema generation
- Non-nilable fields auto-required, nilable fields optional
- Per-field descriptions via @[JSON::Field(description: ...)]

## v0.38.5 (2026-06-10)

### Changed
- Deep inventory sweep — deduplicated parity plan, all 2186 source API items tracked
- 28 spec files, 94 tests passing

## v0.38.4 (2026-06-10)

### Added
- **InvalidToolCallResolution** — non-streaming agent loop validates tools via hooks
  - Fail, Retry, Repair, Skip recovery actions wired into execute_tool_calls
  - resolve_invalid_tool_call orchestrates PromptHook callbacks

## v0.38.3 (2026-06-09)

### Added
- **OpenRouter ResponseImage replay avoidance** — filters tagged images in history

## v0.38.2 (2026-06-09)

### Added
- **Unreplayable reasoning detection** — responses_api iterates all content items, detects reasoning without IDs
- routes content as InputText vs OutputText based on replayability

### Fixed
- Plan checkboxes corrected after sed corruption

## v0.38.1 (2026-06-09)

### Fixed
- System role exhaustive case coverage in 5 provider files (Anthropic, Gemini, Mira, xAI)
- Anthropic System message splitting now matches upstream (hoisted for older models, preserved for Opus 4.8+)
- OpenAI Responses API resilience: tolerates missing assistant IDs, empty text, reasoning without ID
- OpenRouter Client.new overload ambiguity resolved with explicit BearerAuth wrapping

## v0.38.0 (2026-06-09)

### Added
- **Invalid Tool Call Recovery Hooks** — `InvalidToolCallContext`, `InvalidToolCallHookAction` (Fail/Retry/Repair/Skip), `on_invalid_tool_call` on `PromptHook`
- **Anthropic Mid-Conversation System Messages** — `Message::Role::System`, Opus 4.8+ support
- **OpenRouter Prompt Caching** — `apply_prompt_caching(body)` inserts cache_control on system message
- **Embeddings with Usage** — `EmbeddingResponse` struct, `embed_texts_with_usage` on `EmbeddingModel`
- **Tool Server append_toolset Visibility Fix** — appended tools now visible to `get_tool_definitions`
- **JSON Utils deserialize_json_string_or_value** — tolerates object-form streaming arguments
- **Gemini schema improvements** — `flatten_schema`, `resolve_refs`, `parse_ref_path` already ported
- **OpenAI Responses API resilience** — token details optional, missing ID tolerance

### Changed
- **Telemetry** — swapped `opentelemetry-api`/`opentelemetry-sdk` for `tracing.cr`
- **Text::additional_params** — `Text` struct gains `additional_params: JSON::Any?` for provider metadata
- **Anthropic Content** — `Citation` enum (6 variants), `ServerToolUse`, `WebSearchToolResult`, document fields
- **Anthropic streaming** — `ContentDelta::CitationsDelta` and `Unknown` variants
- **Streaming metadata** — `RawStreamingChoice::TextStart` and `TextAdditionalParams` variants
- **Text concatenation fix** — no `\n` insertion between text blocks
- **Null tool args normalization** — `null` falls back to `{}` for struct types
- **All 20 v0.37.0 features** — CompletionCall, Tool Validation, OpenRouter Enhancements, Gemini Tool Protocol, Anthropic Tool Cache Control, Agent hook, null_or_default

### Dependencies
- Added `dsisnero/tracing.cr` (~> 0.5)
- Dropped `wyhaines/opentelemetry-api.cr` and `wyhaines/opentelemetry-sdk.cr`
