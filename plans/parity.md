# crig Parity Roadmap

> **Start here.** New session? Read the [Where we are](#where-we-are) block
> below for the current focus and the next feature, then confirm the working
> tree and a clean baseline (see [Session continuity](#session-continuity)).

The detailed, feature-sized checklist is [plans/v43.md](./v43.md). This file
records where the work stands, is the first thing a session reads, and indexes
the per-area plan files (see [Plan files](#plan-files-status-and-what-is-being-worked-on)
below); the v0.43 phase roll-up and the closed release plans live in
`plans/parity/`. Per-symbol state lives in `plans/inventory/`, not here.

Status legend: `complete`, `in progress`, `not started`.

## Where we are

**Resuming with a small context window?** Read this section top to bottom, then
run the three commands under [Gate baseline](#gate-baseline). That is enough to
pick up; [plans/v43.md](./v43.md) has the per-item checkbox detail and
`plans/inventory/` has per-symbol state (its `missing` rows lag the code — verify
against `spec/` before trusting one).

### Plan files (status, and what is being worked on)

| File | Area | Status |
| --- | --- | --- |
| [`plans/v43.md`](./v43.md) | v0.43.0 checklist, per item | **in progress — work here next**: **the credential sweep's next family** (Phase 9) — the clients holding a bare `api_key : String` (`azure`, `cohere`, `deepseek`, `gemini`, `minimax`, `xiaomimimo`, `zai`, `chatgpt`'s `access_token`), one per commit with a rendering cell; the shared `BearerAuth` is done. Then Cohere's config/redaction leg and the provider deltas. Phase 9's deferred wires and Gemini's `gcp.gemini` alignment are done; Phase 4 is complete except its modality/span item, which lands with Phase 6. Phases 2 (including `Verify` and `Rerank`), 7 and 12's harness are complete — see [Pick up here](#pick-up-here-next-session) |
| [`plans/parity/v43-active.md`](./parity/v43-active.md) | v0.43.0 phase status roll-up + exit conditions | **in progress** (the same phase as above) |
| [`plans/parity/v42-historical.md`](./parity/v42-historical.md) | v0.42.0 plan, all phases | complete — closed, do not restart |
| [`plans/parity/v41-and-earlier.md`](./parity/v41-and-earlier.md) | v0.41.0 – v0.39.0 plans | complete — closed |
| [`plans/v43_phase_0_triage.md`](./v43_phase_0_triage.md) | v0.43.0 delta triage detail (Phase 0) | complete |

Only one phase is live at a time. Resume from **Pick up here** below, take the
item it names in `plans/v43.md`, and refresh this file's **Where we are** block
plus the `plans/parity/v43-active.md` phase row when the item or phase lands.

### Pick up here (next session)

**Current focus: the credential sweep, one family at a time** (upstream #2546).
The shared `Crig::BearerAuth` now holds a `Wire::Secret`, which covers every
client built from it. What is left is the clients that hold a bare
`api_key : String` (or, for ChatGPT, `access_token : String`) and therefore
still render their token in `#inspect`: `azure`, `cohere`, `deepseek`,
`gemini`, `minimax`, `xiaomimimo`, `zai`, `chatgpt`. Take one per commit:

1. Wrap the field in `Crig::Wire::Secret` (or reuse the family's existing
   credential type), read it through one accessor, and keep every call site on
   that accessor — `AnthropicKey`, `VoyageAI::VoyageAiConfig` and `BearerAuth`
   are the three worked examples.
2. Pin a rendering cell per family: the token reaches the request, and neither
   `inspect` nor `to_s` states it (`spec/crig/providers/oauth_context_redaction_spec.cr`
   and the VoyageAI config cell are the templates; write it red first).
3. Note in the plan which families are done, so the sweep can resume cold.

**Then, Phase 9's remaining queue**, registered in its **Deferred into this
phase** list: Cohere's configuration and redaction leg
(`a_config_reloads_without_its_credential` and the sentinel property), and the
provider deltas — Anthropic-compatible streaming, the
Cohere/VoyageAI/Doubleword/HuggingFace/Mistral/Venice deltas, and the
typesafeai provider.

Everything else the unified error unblocked has landed (`Model#verify`'s
verdict, a failed page's `with_route`, the transport's failures, the relay's
report, `EncodeError` on every encode path, the wire/writer stand-ins, the
embedding boundaries, the whole `error/tests.rs` taxonomy ledger, and the
credential/diagnostic redaction on every surface that has a wire). Phase 2's
operations, Phase 7 and Phase 12's cassette harness are complete, and Gemini
now reports upstream's `gcp.gemini` name everywhere it states one.

**Known gaps found while landing the recent work** (each small, each with an
upstream cell, none blocking the items above):

- **A flushed tool call before a terminal error is lost.** The port decodes a
  whole reply before yielding anything, so upstream's
  `flushed_tool_call_then_error` (a call fully delivered, then an error — the
  call must be yielded before the failure) and
  `a_transport_error_follows_the_delivered_tool_call` cannot pass as written.
  Fixing them means carrying an in-band error item through the raw-choice
  stream so the consumer sees the call first.
- **`SummaryPartChunkPart` has not had the content-part treatment.** It still
  requires a string `type`/`text` and raises on an unmodeled tag, where
  `ContentPartChunkPart` now preserves one verbatim.
- **The ported wires are not serializable.** Upstream stores a *wire*; the port
  stores its `OpenAIConfig` and rebuilds the wire from it, which is why the
  storage cells reload the configuration. `VoyageAI::Wire::Rerank` now
  serializes itself (credential as the sentinel), so it is the working example.

### Last landed (newest first; full history in `git log --oneline`)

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

- `9d7bdfa` Phase 4 — **the final cut** of "Retiring `CompletionError`":
  `Crig::Completion::CompletionError` is deleted, so every provider failure is
  `Crig::ProviderError`. The last eight raise sites were converted by what
  failed — `completion/request.cr`'s five message/replay refusals and
  `agent/completion.cr`'s three tool-choice guards are `ProviderError.request`
  (upstream's `validate_message_content` returns `Result<(), ProviderError>`),
  Perplexity's three decode refusals are `.response`, Venice's unknown
  web-search mode is `.request`, Groq's non-success listing page is the
  preserved reply as the Gemini cell is, and `streaming/parts_accumulator.cr`'s
  unparseable streamed tool input is `.malformed_tool_input` carrying the same
  `Operation::MalformedToolInput` payload the writer builds (tool name, call id
  — the provider's own, else the wire id — verbatim arguments, the parser's
  words). `AgentRunner#retryable_provider_failure?` is gone; `call_model` and
  `open_stream` rescue `ProviderError` and read `#retryable?`. The
  `PromptError`/`StreamingError` `completion_error` carriers and
  `PromptError::Kind::CompletionError` stay because upstream keeps that variant
  (`run/response.rs`) and the `"CompletionError: "` message prefixes match
  upstream's spelling. Coverage: `spec/crig/completion/error_spec.cr` keeps only
  `StructuredOutputError` (the file is now `structured_output_error_spec.cr`,
  since the type it was named for is gone); the funnel/code/helper specs
  exercise `ProviderError` (the funnel's cells now assert the one preserved-reply
  display); request-validation, reasoning-replay, tool-choice, the five
  `reasoning_issuer_spec.cr` cells, the Hugging Face/Together refusals and
  `agent/provider_retry_spec.cr` (legacy-family duplication dropped) moved with
  the behaviour; `streaming/canonical_model_spec.cr` gains the malformed
  streamed-input payload cell. `make format`, `make lint`, `make test` (2999
  examples) green.

- `b50be6b`/`c660f18`/`749f3b3`/`0a2ff9f` Phase 4 — the non-chat legacy families
  speak the unified error (slice 5 of "Retiring `CompletionError`", one commit
  per family): Anthropic, Cohere, Mistral and Ollama. Each one pins its
  classification red-first in `spec/crig/providers/<family>/
  error_boundaries_spec.cr` (9 + 11 + 11 + 7 cells), converts request building
  to `EncodeError.request` behind a model boundary and reply reading to
  `ProviderError.response`/`.json`, keeps a non-success reply's status, body,
  headers (and Anthropic's request id), and reports the reply envelope's own
  words as `.provider`. Two pre-existing defects surfaced and were fixed:
  Cohere's not-an-assistant refusal was a bare `Exception`, and Mistral's
  `to_core_message` assistant/tool branches did not compile when instantiated.
  Measured after this slice: 23 `CompletionError` occurrences in `src/` and 64
  across 27 spec files.

- `8f2a6ac` Phase 4 — OpenRouter speaks the unified error (slice 4 of "Retiring
  `CompletionError`"): `openrouter/{completion,streaming}.cr` raise
  `ProviderError` — request building (`UserContent.from_openai`/`from_core`,
  `Message.from_openai`/`from_core_message`) is `EncodeError.request` behind a
  `#request_body` boundary, reply reading is `ProviderError.response`, the
  reply envelope's own `message` is `.provider`, and a streamed completed tool
  call with unparseable arguments is now
  `ProviderError.malformed_tool_input` carrying an
  `Operation::MalformedToolInput` payload. Coverage: new
  `spec/crig/providers/openrouter/error_boundaries_spec.cr` (13 cells), plus
  the converted OpenRouter specs. Measured after this slice: 121
  `CompletionError` occurrences in `src/` and 78 across 31 spec files.

- `752f63b` Phase 4 — Gemini speaks the unified error (slice 3 of "Retiring
  `CompletionError`"): `completion.cr`, `streaming.cr`, `client.cr`,
  `cached_content.cr`, `interactions_api.cr`, `interactions_api/streaming.cr`
  and `model_listing.cr` raise `ProviderError` (or `Crig::EncodeError` on a
  request-building path, converted at each model's own `#build_request` and in
  the cached-content client). Reply reading — the hand-rolled enum decodes, the
  response conversion's refusals, the interactions no-outputs refusal and an
  image output with no media type or body — is `ProviderError.response`; a
  malformed stream frame is `.json`; a blocked prompt is the provider's
  preserved response (code, refusal for `SAFETY`/`BLOCKLIST`/
  `PROHIBITED_CONTENT`, transient for `OTHER`/unknown); cached-content expiry is
  `ProviderError.cache_expired(name, reply)`, so those cells now read
  `error.cache_name`; request building (system message, tool-schema conversion
  and `$defs`/`$ref` resolution, cache handle/validate/`with_cached_content`,
  the interactions `response_mime_type` requirement) is `EncodeError.request`.
  New `spec/crig/providers/gemini/error_boundaries_spec.cr` pins 16 upstream
  cells (written red before the conversion), and the family's existing specs
  moved with it. Measured after this slice: 166 `CompletionError` occurrences
  in `src/` and 86 across 33 spec files.

- `b8f245b` Phase 4 — the OpenAI family's Chat half and xAI speak the unified error
  (slice 2b of "Retiring `CompletionError`"): the shared Chat conversion in
  `openai/completion.cr` splits by direction — request building
  (`from_core_message`, the `UserContent`/`Message` serializers,
  `tool_result_image_url`, `document_user_content`, the empty-history refusal,
  `refuse_tools_on_reasoning_chat!`) is `EncodeError.request`, reply reading
  (`from_json_value`, `parse_*`, the truncated tool-call policy,
  `to_completion_response`) is `ProviderError.response`. xAI's request items
  are `EncodeError.request` behind a `#build_request` boundary, its 2xx
  envelope is `ProviderError.provider`, a missing payload or empty output is
  `ProviderError.response`, and its streamed refusal keeps its headers. The
  Chat wire's `ChatEvent#failure` carries `ProviderError`, an empty turn is
  `ProviderError.response(EMPTY_RESPONSE_ERROR)`, the compatible-SSE helper
  returns `ProviderError?` (the documented divergence retires), and
  `PromptError#completion_error`/`StreamingError#completion_error` hold
  `ProviderError` (gotcha 4). Coverage: the Chat/xAI cells listed in
  `plans/v43.md`. Measured after this slice: 235 `CompletionError` occurrences
  in `src/` and 113 across 42 spec files.

- `180a12b` Phase 4 — the OpenAI Responses half speaks the unified error (slice 2a
  of "Retiring `CompletionError`"): `responses_api.cr` and
  `responses_api/{streaming,websocket,request_builder,decoder}.cr` raise
  `Crig::ProviderError` (or `Crig::EncodeError` on a request-building path)
  instead of the stand-in. The classification follows direction, as upstream
  splits the two: core → wire conversions
  (`Message.from_core_message`, the `InputItem`/`InputContent`/`Output`/
  `AssistantContentType` serializers, `convert_user_content`,
  `require_call_id`, the builder's empty-input and specific-tool-choice
  refusals) are `EncodeError.request`, with the legacy model converting at
  `#build_request` (reused by the websocket session) so a model-level caller
  sees `ProviderError.request`; wire → core reads are
  `ProviderError.response`, and the chunk defects that were `json_error` are
  `ProviderError.json`. A non-success reply keeps its status, body, request id
  and headers; a 2xx error envelope is `ProviderError.provider`; a reply whose
  stream ended without its terminal object is `ProviderError.truncated`. The
  websocket session's refused upgrade keeps the reply whole, a connection or
  handshake failure is the non-retryable transport failure, and an error event
  is `from_provider_body`. Coverage: the Responses, websocket and
  request-id/response-metadata cells listed in `plans/v43.md`.
  Measured after this slice: 328 `CompletionError` occurrences in `src/` and
  128 across 48 spec files.

- `8d8b7e3` Phase 4 — the compatible adapters' tail speaks the unified error (slice 1 of
  "Retiring `CompletionError`"): Mira, DeepSeek, Groq, Hyperbolic, Copilot's
  Responses half and the shared `Internal::GenericCompletionModel` helper raise
  `Crig::ProviderError` instead of the stand-in. Each site is classified by what
  failed — a reply that does not answer the request is `ProviderError.response`
  (no choices, the round-tripped message shape, an unknown role/tool type,
  `EMPTY_RESPONSE_ERROR`), DeepSeek's legacy envelope is
  `ProviderError.provider`, Groq's unbuildable request is
  `ProviderError.request`, and a non-success reply is the preserved
  `from_http_response` plus its headers and the adapter's request-id header.
  DeepSeek's answerless reply is now the response failure upstream's `Vec` ends
  in rather than the `OneOrMany.many` shim's `EmptyListError`: the emptiness
  test runs before it. Coverage:
  `spec/crig/providers/compatible_error_boundaries_spec.cr` (10 cells).
  Remaining in Phase 4: the final cut that deletes the type (with the last
  shared raise sites and the retry bridge), the tool/memory report conversions,
  the error-taxonomy specs, credential redaction, and the modality builders.

- `45cf101` Phase 4 — the embedding boundaries speak the unified error
  (upstream #2561,
  #2582): the width refusal is `ProviderError.mismatched_dimensions` (retiring
  `Wire::MismatchedDimensionsError`, with the payload read through
  `#dimensions`), the vector/document count refusal and the embeddings
  decoder's missing-usage refusal are `ProviderError.response`, and the
  OpenRouter and Copilot embedding models no longer translate wire failures
  into `EmbeddingError`. `RerankError` stays with VoyageAI's legacy reranker,
  which has no wire. Coverage: `spec/crig/wire/capabilities_spec.cr`,
  `spec/crig/operation/embedding_spec.cr`,
  `spec/crig/providers/openai/wire/embedding_wire_spec.cr` and
  `spec/crig/providers/openrouter/non_chat_wires_spec.cr`. Remaining in Phase 4:
  the legacy adapters' `CompletionError`, the tool/memory report conversions,
  the error-taxonomy specs, credential redaction, and the modality builders.

- `aee6c86` Phase 4 — the wire and writer speak the unified error
  (upstream #2538, #2582): a reply whose frames ran out raises `ProviderError.truncated` (kind
  `Response`, retryable) instead of `Wire::TruncatedError`; the writer raises
  `ProviderError.malformed_tool_input` and `ProviderError.duplicate_call_id`
  instead of the two `Operation` exceptions, and `Operation::MalformedToolInput`
  became the *payload* the failure carries (upstream's `error::MalformedToolInput`
  value) — read back through `ProviderError#malformed_input` and the report's
  detail. The relay treats only a truncated failure as end-of-relay and relays
  every other failure as its report; the agent's recovery seam takes the payload
  off the unified failure. Coverage: the truncation cells across
  `spec/crig/driver`, `spec/crig/streaming`, `spec/crig/wire` and the Chat unary
  body spec, and the writer cells in `spec/crig/operation` and
  `spec/crig/providers/openai/wire/chat_stream_spec.cr`. Remaining in Phase 4:
  the legacy adapters' `CompletionError` (and the embedding/rerank wrappers),
  the tool/memory report conversions, the error-taxonomy specs, credential
  redaction, and the modality builders (Phase 6's spans).

- `ab03424` Phase 4 — every request-building failure is a request error
  (upstream #2586,
  #2582): `Crig::EncodeError` is upstream's wrapper, converting only into
  `ProviderError::Request` and carrying that failure's message. Every encode
  refusal raises it — the Chat wire's file-id and llama.cpp/Moonshot tool-choice
  refusals, Mistral's unsupported content, the Groq native-tools payload, the
  shared Chat builder's tool-choice/tools/function-tool refusals and its
  image-in-a-tool-result conversion failure, and the `Verify`/`Rerank`/
  `Embeddings` wires' endpoint and parameter refusals. `Driver::Model` converts
  it into the operation's request failure (upstream's `?`), and the adapters
  that share the Chat conversion or wrap the embedding wires convert at their
  boundary. `Wire::RequestError` is retired; `Operation#validate` rejects with
  the unified request failure. Coverage: `spec/crig/encode_error_spec.cr` plus
  every wire spec whose refusal message is unchanged. Remaining in Phase 4: the
  rest of the stand-in families (`Wire::TruncatedError`, `MalformedToolInput`,
  `DuplicateCallId`, `CompletionError`), the tool/memory report conversions,
  the error-taxonomy specs, credential redaction, and the modality builders
  (which move with Phase 6's spans).

- `c8c4d86` Phase 4 — the relay's report and `PromptError::Report`
  (upstream #2582):
  `PromptError` gained `Kind::Report` carrying a delivered `ErrorReport` as its
  message (unprefixed, as upstream renders it) with the provider facts
  forwarded from a wrapped completion error or the report;
  `PromptError.report(report, chat_history)` is the `From<ErrorReport>` bridge,
  and `malformed_tool_input` now raises a `Report` holding a plain `Response`
  failure (upstream's `malformed_tool_input_report`). A streamed reply's
  failure now crosses the bus as its report
  (`ProviderError.relayed(error.report)`), so a relayed stream surfaces that
  report's kind and message. Coverage: `spec/crig/completion/prompt_error_spec.cr`,
  `spec/crig/streaming/relayed_spec.cr` (the ported
  `a_relayed_error_keeps_its_kind`) and the agent cells asserting a rejected
  call fails with the report. Registered gap: `StreamingError::Report`'s
  crossing has no producer until the streaming engine speaks reports.
  Remaining in Phase 4: the tool/memory report conversions and the
  request-error classification (`EncodeError`).

- `bbd50f9` Phase 4 — a failed listing page names its provider and path
  (upstream
  `model/listing.rs::with_route`, #2582): `Crig::Model.with_route` records
  `provider=… path=…` as the preserved reply's route (displayed, never
  serialized) and turns a JSON/response failure into a response error naming
  that context and a bounded body preview. `Driver::Model#call_routed` names the
  reply's own route when it opened, else the concrete request path, and
  `Model#list` reads every page through it. Coverage:
  `spec/crig/model/listing_spec.cr` (the four ported `model/listing/tests.rs`
  cells) and `spec/crig/driver/listing_spec.cr`. Registered gap: the
  decode-failure side is reachable end to end only once the decoder's
  stand-ins become `ProviderError` (the Phase 4 stand-in item). Remaining in
  Phase 4: the relay's `ErrorReport`/`PromptError::Report`, the tool/memory
  report conversions, and the request-error classification.

- `c71c59a` Phase 4 — the credential verdict (upstream #2582,
  `client/verify.rs`):
  `ProviderError.authentication` reclassifies a 401 or 403 reply as
  `InvalidAuthentication` while keeping the reply (status, body, headers, request
  id) and never retrying it; every other verification failure is unchanged, and
  `ProviderError#preserved_reply?` tells a preserved reply from a verdict
  already read off one. `Driver::Model#verify` runs the verify operation's empty
  request and reclassifies the failure — a model whose operation has no empty
  request is a compile error, as upstream's `Wire<Op = Verify>` bound is.
  Coverage: `spec/crig/driver/verify_spec.cr` (ported from
  `client/verify/tests.rs`) plus the Phase 2 wire cells. Remaining in Phase 4:
  a failed page's `with_route`, the relay's `ErrorReport`/`PromptError::Report`,
  the tool/memory report conversions, and the request-error classification.

- `5ebf51b` Phase 4 — the transport's failures are the unified error (upstream #2582):
  `Driver::HttpTransport` now raises `Crig::ProviderError` instead of the
  `CompletionError` stand-in, so a unary failure keeps its HTTP status, headers
  and body on the raised error (the streamed rejection already did): a
  non-success reply is `ProviderResponse` with status/body/headers/request id,
  a transport-reported failure keeps what its error names (request id read off
  the failure's own headers, as upstream's transport does), a response-less
  failure is `Http`, a reply that is not the event stream an SSE wire asked for
  is `Http` carrying no provider response (upstream keeps none: the framer read
  nothing the provider said), and a multipart stream request is `Request`. The
  run's retry loop now reads the verdict from either family
  (`AgentRunner#retryable_provider_failure?`) while the stand-ins survive.
  Coverage: `spec/crig/driver/http_transport_spec.cr`,
  `spec/crig/providers/openai/wire/chat_wire_transport_spec.cr`,
  `spec/crig/providers/openai/chat_wire_model_spec.cr` and
  `spec/crig/agent/provider_retry_spec.cr` (upstream `driver/tests.rs`'s
  transport-reported, non-success-response and wrong-content-type cells, plus
  the no-provider-response case). Remaining in Phase 4: the relay's
  `ErrorReport`/`PromptError::Report`, the tool and memory report conversions,
  and the request-error classification.

- `e1e8f6d` Phase 4 — the unified operation error (upstream #2582, #2586):
  `Crig::ProviderError` is now the one failure type of every provider
  operation, with upstream's variants (`Http`, `Json`, `Url`, `Request`,
  `Response`, `Provider`, `ProviderResponse`, `InvalidAuthentication`,
  `CacheExpired` with its handle, `MismatchedDimensions`,
  `MalformedToolInput`, `Relayed`, `Truncated`, `DuplicateCallId`) and the same
  display for each. The constructor is the classification: kind, display and
  retry verdict are derived from what the error carries, so a fill
  (`with_provider_request_id`/`with_response_headers`/`with_provider_status`/
  `with_provider_code`/`with_transient`) changes what it says, relayed reports
  included. `Crig::ErrorKind` carries the stable snake-case codes and
  serializes as its code; `Crig::ErrorReport` is the wire form (kind,
  retryable, message, code, http status, refusal, source chain, request id,
  preserved reply, structured detail) and round-trips through JSON with
  headers excluded; `ProviderError.retryable_status` is the shared status
  table and `transient_transport` classifies response-less failures. A
  preserved reply now serializes as upstream writes it (`status` and
  `provider_request_id` always present). Coverage:
  `spec/crig/provider_error_spec.cr` and `spec/crig/error_report_spec.cr` (the
  sign-off tables and report goldens of `error/tests.rs`). Registered
  deferrals: `ProviderError#boundary` at Phase 6, `ErrorReport.from(
  VectorStoreError)` at Phase 10, the effect-bus kinds at Phase 12, and the
  tool/memory report conversions with the tool-surface item. The
  request-error classification (`EncodeError` on every encode path) and the
  Phase 4 verdict items remain.
- `5b7ed13` Phase 2 — `Verify` and `Rerank`, the last two non-completion operations
  (upstream `operation/verify.rs`, `operation/modality.rs`'s `Rerank`, and
  `providers/openai/wire/modality.rs`, #2538). `Crig::Operation::Verify` takes
  an empty request and answers with a `Verified` unit (Crystal's spelling of
  upstream's `()`); `VerifyDecoder` classifies every frame as known and ends on
  EOF too, so a 2xx with no body at all still verifies, and the OpenAI family's
  `Wire::Verify` (`OpenAIConfig#verify`) `GET`s the dialect's verification path
  and refuses a dialect that checks credentials another way (Copilot's token
  exchange) with the upstream message. `Crig::Operation::Rerank` takes a
  `RerankRequest` (query + documents), ends in the v0.43 `RerankResponse`
  (results, optional model, usage, `provider`/`response_id`/
  `provider_request_id`/`raw`), and its `Stamped` fold writes the driver's
  facts once; the OpenAI family's `Wire::Rerank` (`OpenAIConfig#rerank`,
  `#with_top_n`) posts the query, documents, model and cut to the dialect's
  rerank path, refuses a dialect with none, declares the dialect's batch limit
  (llama.cpp 1024, others none), and decodes either score key
  (`relevance_score`/`score`) and either document echo
  (`document`/`text`) while keeping the provider's order. Coverage:
  `spec/crig/operation/verify_spec.cr` and
  `spec/crig/operation/rerank_spec.cr`. Divergences: `Model#verify`'s 401/403
  reclassification and the `Verify` wire's authentication verdict are owed by
  Phase 4, and `Rerank`'s `Traced` span by Phase 6 — both registered in those
  phases' **Deferred into this phase** lists.
- `7fdcbab` Phase 7 — Copilot's non-chat routes on the v0.43 wires (upstream
  `providers/copilot/wire.rs`, #2538): `Copilot::Client#config` states the
  COPILOT dialect, the session token and the token-derived endpoint, and
  `#identity_headers` carries the editor envelope. `EmbeddingModel` keeps its
  public surface but drives the shared `Wire::Embeddings` through
  `Driver::Model` + `HttpTransport` — the dialect's model table resolves the
  width (1536 for `text-embedding-3-small`, none for Ada), `max_documents` comes
  from its embedding quirks (1024, `requires_usage: false`), and the batch's
  vectors pair with the documents sent. The catalogue is a wire of Copilot's
  own (`copilot/models.cr`, upstream `Copilot::Models`): its decoder reads
  `vendor` as `owned_by` and `capabilities.type` as the model type, which the
  shared `Wire::Models` entry does not carry, and `CopilotModelLister` drives it
  through the transport with the envelope instead of a hand-built `GET`.
  Coverage: `spec/crig/providers/copilot/non_chat_wires_spec.cr` — the recorded
  embeddings and catalogue cassettes, the resolved width (Ada excluded), the
  envelope on both routes, and both production-transport cells. The recorded
  Copilot reply exposed a latent port bug it shares with the shared wire:
  `CompatibleEmbeddingResponse` and its `EmbeddingData` entries declared their
  defaults on the readers, where `JSON::Field(default:)` does not apply, so a
  relay that omits `object`/`model`/`index` failed to decode (upstream defaults
  them to the empty tag and zero).
- `6fee74f` Phase 12 — slice C, the corpus-scale cell (upstream
  `crates/rig-cassette/tests/providers/openai/cassette/truncated_turn_matrix.rs`,
  #2538): `truncated_turn_matrix` is ported whole — 16 recorded cells covering
  the Chat Completions unary and streamed shapes of a budget-spent reasoning
  turn, its usage and `raw` view, tools present, the non-reasoning partial-text
  control, the untouched completed turn, the Responses controls, and the
  cross-surface parity cell. The harness grew what a matrix needs:
  `Cassette.matrix` selects one matrix directory (per-spec corpus selection),
  a cassette file's every YAML document is read so a call recorded twice
  replays in order (found by the transport-agreement cell), and
  `Recording#verify!` is the partial-read check. The agent-level cell needed
  implementation: `Completion.turn_delivered_no_answer` (upstream
  `completion/message.rs`) and `FinishReason#no_answer_message` (upstream
  `completion/request.rs`) now make an answerless truncated turn fail with the
  budget named instead of reaching the caller as empty, which also needed the
  run's `truncating_finish_reason` and an empty-turn-safe `record_model_response`
  (`OneOrMany.many` raises on an empty list). Coverage:
  `spec/crig/cassette/truncated_turn_matrix_spec.cr` and
  `spec/crig/completion/turn_answer_spec.cr`.
- `ead7fa2` Phase 12 — the first recorded cells (upstream
  `providers/openai/wire/chat/tests.rs`, #2538, #2617) driven from the
  committed corpora: the text turn and its tool-call twin fold alike from the
  unary and streamed shapes of `raw_capture_matrix`/`raw_stream_capture_matrix`
  (the tool call arrives whole in one body and in two fragments in the other,
  so the agreement is the synthesis working; each call id is checked against
  its own recording's bytes), each mode's encoded body equals the `when:` body
  the cassette recorded, and the two terminal-record cells read the provider
  record back out of `raw` (`service_tier`, `system_fingerprint`, `object`, the
  recorded response id and usage). Coverage:
  `spec/crig/cassette/recorded_chat_turns_spec.cr`.
- `e2effa3` Phase 12 — the cassette replay harness's engine (slice A, upstream
  `rig-cassette` #2397/#2443). `Crig::Cassette` under `spec/support/cassette/`
  (stdlib `YAML`, test-only, no shard) reads a cassette in place from the pinned
  `vendor/rig` (`CASSETTES_DIR` default, `cassettes_dir=`/
  `reset_cassettes_dir`/`CRIG_CASSETTE_ROOT` to move the corpus, absolute paths
  as given), matches a request on method + path + query multiset + every
  recorded header + body (parsed JSON with key order free, byte-exact
  otherwise, base64 decoded when marked), and replays the reply through
  `HttpClientExt` so `Driver::HttpTransport` keeps status handling, SSE framing
  and the request-id header on the production path. Consumption is per
  interaction and tracked by position; unmatched, reused, unread and malformed
  cassettes each raise their own error (upstream answers an unmatched request
  with a 404 and records the miss — documented divergence). Coverage:
  `spec/crig/cassette/replay_spec.cr`.
- `0378b58` Phase 7 — OpenRouter's non-chat routes on the v0.43 wires (upstream
  `providers/openai/wire/modality.rs` over the OPENROUTER dialect, #2538):
  `OpenRouter::Client#config` states the dialect, credential and base URL as
  `OpenAIConfig`, and `#identity_headers` carries the gateway's app envelope.
  `EmbeddingModel` keeps its public surface but drives `Wire::Embeddings`
  through `Driver::Model` + `HttpTransport` (the batch limit from
  `EmbeddingQuirks`, `requires_usage: false` legal, base64 refused before the
  request), and the catalogue lister reads `Wire::Models`, decoding
  `context_window` and `top_provider.max_completion_tokens` — the previous
  client lister never compiled, because it raised a struct. `Wire::Embeddings`
  and `Wire::Models` gained `with_headers`. Coverage:
  `spec/crig/providers/openrouter/non_chat_wires_spec.cr`.
- `bce3a04` Phase 7 — the OpenAI `Embeddings` and `Models` wires (upstream
  `providers/openai/wire/modality.rs`), the provider side of Phase 2's
  non-completion operations. `Wire::Embeddings` encodes a batch as the dialect's
  request and reports the capabilities the reply is measured against; the width
  comes from the caller, the dialect's model table, or OpenAI's shared table,
  goes in the field that dialect spells (`dimensions`, `output_dimension`, or
  none), and is refused before the request when a documented model cannot honour
  it. `Wire::EmbeddingsDecoder` folds the reply into the operation's end and
  fails a usage-less reply where the dialect guarantees usage. `Wire::Models` and
  `ModelsDecoder` read the one-page catalogue into normalized model entries. The
  dialect table gained the per-dialect embedding policy (`EmbeddingQuirks`,
  `ModelWidth`, `AcceptedWidths`, `DimensionsField`) with Mistral's and
  Doubleword's width tables, and `OpenAIConfig#embedding`/`#models` build both
  wires. Coverage: `spec/crig/providers/openai/wire/embedding_wire_spec.cr` — the
  eleven embedding/listing cells of `wire/modality/tests.rs` with the recorded
  cassettes inlined; the Azure cell asserts the request target and
  `OpenAIConfig#uri`, because a Crystal request carries no host (documented
  divergence).
- `5d636f6` Phase 2 — the non-completion operations (upstream
  `operation/modality.rs` and `operation/listing.rs`).
  `Crig::Operation::Embedding` takes the documents and
  ends in the ported embedding response; `Crig::Operation::Embedded` is its fold,
  which checks every returned width against the caller's declaration
  (`MismatchedDimensionsError`), rejects a reply whose vector count differs from
  the documents sent, pairs the vectors with the documents positionally, and
  writes the driver's facts onto the response through `Crig::Operation::Stamp`
  (an empty or absent model, response id or request id is no id) — the stamping
  rules upstream states on the unported rerank/transcription responses.
  `Crig::Operation::ModelListing` takes the cursor of the page to read and ends
  in `ModelPage` (a page's models plus the next cursor), and
  `Crig::Driver.follow_cursors` follows every continuation, stopping on an
  absent cursor, a cursor that repeats the one just answered, or the 1000-page
  ceiling, warning on the two guards; `Driver::Model#list` reads every page and
  concatenates them. `Embeddings::EmbeddingResponse` gained the driver-written
  `provider`/`model`/`response_id`/`provider_request_id`/`raw` facts and moved to
  its own file. Coverage: `spec/crig/operation/embedding_spec.cr` (the
  `an_embedding_fold_writes_the_drivers_facts` cell of
  `operation/modality/tests.rs`, the shared stamping cells upstream asserts on
  the rerank fold, and the fold's pairing/width/count contracts) and
  `spec/crig/driver/listing_spec.cr` (the five paging cells of
  `driver/tests.rs`, the warning cell through `Log.capture`). Divergences: a
  failed page is not yet annotated with the provider and request path
  (`model::listing::with_route` waits on Phase 4's unified error), and `Traced`
  (the telemetry fold) waits on Phase 6.
- Phase 7 — the `OpenAiWire` dialect configuration (slice 3 of the OpenAI
  family). The dialect table is data now: `Wire::Dialect` holds each provider's
  identity (name, base URL, credential variable, base-URL override, request-id
  header, alternative credential) and `Wire::Quirks` holds its policy (auth,
  flagship completion route, every operation path, root-relative routes,
  modality-in-path, rerank path, gateway env aliases, default instructions,
  caller identity, `ResponsesQuirks`), with `Wire::Dialects.all`/`by_name`
  registering the 21 dialects. A dialect stores as its registered name — a
  modified definition refuses to persist and an unknown name is an error naming
  it. `Crig::Providers::OpenAI::OpenAIConfig` is the storable configuration
  (`Wire::Secret` redacts the credential; `deny_unknown_fields` rejects an
  unknown key): `chat`/`responses`/`completion` rebuild the ported wires,
  `uri`/`modality_uri` resolve a dialect's paths (Azure's deployment-in-URL and
  api-version, llama.cpp's root-relative routes, the router's model-addressed
  modality endpoints), `authenticate`/`headers` apply the credential and the
  caller identity, and `from_env_with` reads the dialect's own variables. The
  ChatGPT client produces that configuration and builds its wire from it.
  Coverage: `spec/crig/providers/openai/config_spec.cr` and
  `spec/crig/providers/openai/wire/dialect_table_spec.cr` — the fifteen cells of
  `providers/openai/wire/tests.rs` plus the OpenAI legs of
  `wire/secret/tests.rs` (verify/rerank asserted on the configuration because
  those operations are not ported; storage cells reload-then-rebuild because the
  ported wires are not serializable), and
  `spec/crig/providers/chatgpt_dialect_spec.cr` for the headers the gateway
  receives.

- Phase 7 — the ChatGPT provider on the Responses wire. `completion` and `stream`
  now drive `Responses` + `Driver::Model` + `HttpTransport` instead of a
  hand-rolled request and decode, so a unary call and a streamed one fold through
  the wire's decoder, the caller identity the gateway expects (`originator`,
  `user-agent`, a per-request `session_id`, the account id) travels with each
  request, and the dead plumbing is gone. Coverage:
  `spec/crig/providers/chatgpt_dialect_spec.cr` — the five dialect cells plus a
  unary and a streamed fold of the gateway's event stream (text, usage, response
  id, message id, the terminal record as `raw`), read from a local socket.

- Phase 7 — the Responses wire's decoder and fold (slice 2 of
  `responses_api/wire.rs`). `Responses#decoder` returns the ported
  `ResponsesDecoder`: one state machine for the SSE stream, a unary body and a
  replayed body. It aggregates text and refusal deltas per message item (by id,
  else output slot, so a two-item reply keeps two parts), keeps one reasoning
  part per output slot closed by the item's restatement (or published whole when
  no delta built it), buffers tool calls through the writer, treats an unmodeled
  item as a verbatim unknown, records the terminal `response.completed` object as
  the turn's `raw`, and merges only the terminal text no delta delivered. The
  wire's contract selects envelope repair (codex) and the upstream reasoning
  issuer (a relaying gateway). Frame reading moved into a shared
  `ResponsesFrames` module — the known-type set, frame parsing, envelope repair
  and failure detection — so the model-level fold and the wire cannot drift, and
  the raw-reasoning frames (`response.reasoning_text.delta`/`.done`) are modeled
  now. Coverage: `spec/crig/providers/openai/wire/responses_wire_decode_spec.cr`
  — upstream `wire/tests.rs`'s two `fold_alike` cells driven through
  `driver::Model` over the HTTP transport, a two-message-item reply, the
  failed/replayed/unknown-item cases, and reasoning repair.

- Phase 7 — the Responses wire's descriptor and encoder (slice 1 of
  `responses_api/wire.rs`). A `Responses` wire holds the provider name, model,
  base URL, contract, its own tools, the strict-tools flag, the instruction
  placement, the gateway's instructions, caller headers and the endpoint path,
  and reports a `Descriptor` whose xAI contract declares that native structured
  output does not compose with tools. `encode` builds the body through the
  conversion the model already used — lifted into a client-free
  `ResponsesRequestBuilder` so both callers produce the same turn — appends the
  wire's tools (strict-normalized when asked), merges the gateway's instructions
  ahead of the caller's without repeating them, applies the codex parameter
  subset (`store: false`, the encrypted-reasoning include, no sampling,
  metadata or structured output), sets `stream` from the mode or the contract,
  and frames `Whole` unary / `Sse` streamed with `x-request-id` as the reply's
  request-id header and the endpoint path as its route. The codex contract
  always asks for a stream and relaxes the content type. The ChatGPT provider's
  request rules now come from this wire (`responses_request`), so its dialect
  spec exercises them once rather than twice. Coverage:
  `spec/crig/providers/openai/wire/responses_wire_spec.cr` — the two upstream
  encoder cells (`a_streamed_request_asks_for_a_stream_and_a_unary_one_does_not`,
  `the_chatgpt_dialect_always_streams_and_relaxes_the_content_type`), the xAI
  capability characterization, each dialect's endpoint, and the descriptor/route
  /header facts.

- Phase 7 — a Responses reasoning item's visible text and signature survive both
  folds. A reasoning item may state its text in `content` (`reasoning_text`
  blocks) rather than in `summary`, and a gateway relaying another vendor's
  reasoning attaches that vendor's `signature` to it; the port modelled only
  `summary` and `encrypted_content`, so such an item folded to nothing (or to a
  part without its text). `OutputReasoning` now carries `content` and
  `signature`, and one builder (`OpenAI.reasoning_content_blocks`) produces the
  blocks in upstream's order — summaries, visible text, the signature on the
  last text block (or on an empty one when the item carried no text), then the
  encrypted payload — used by the unary fold and by the streamed one, which now
  emits a whole reasoning part carrying every block (one choice per part, since
  the accumulator appends a part per whole-part event). Coverage:
  `spec/crig/providers/openai/responses_reasoning_content_spec.cr` — the
  streamed/unary parity for a content-only item, the signature rule, and the
  summary/text/encrypted order.

- Phase 7 — Responses stream frames are classified before they are decoded. A
  frame whose `type` rig does not model (`response.rocket_launch`) is now
  skipped for forward compatibility — before, its shape was parsed first, so an
  invented event without the envelope fields failed the reply — while a frame
  whose type *is* known but whose payload is wrong (`usage: "banana"` on
  `response.completed`) raises a JSON-kind error instead of silently ending the
  reply as truncated. Decoding the invented frame's shape exposed a second gap:
  function-call argument frames (`response.function_call_arguments.delta`/`.done`)
  carry `item_id` and no `content_index`, so the port's required `content_index`
  had been silently dropping every one of them; the field is optional now, as
  upstream models it (`Option<u64>`), and the fragments reach the assembler.
  Coverage: `spec/crig/providers/openai/responses_frame_classification_spec.cr`
  (`known_terminal_with_malformed_usage_surfaces_error_without_an_end` and
  `unknown_event_type_is_skipped_and_stream_completes`).

- Phase 7 — an unmodeled Responses content part is a no-op, not a failed reply
  (upstream #2258 F8). A `response.content_part.added` frame naming a tag rig
  does not model (a `refusal` part, whose text arrives through its own delta
  events) used to raise "unsupported content part chunk type" and fail the whole
  stream. `ContentPartChunkPart` now has an `Unknown` variant that keeps the
  value verbatim and round-trips it, while a *known* tag with a defective
  payload (`text: 42`) and a non-string `type` (`42`, `null`) stay data-level
  defects of the tagged shape — clean decode errors rather than a crash or a
  silently skipped part. Coverage:
  `spec/crig/providers/openai/responses_content_part_spec.cr` — the five cells of
  `responses_api/streaming/tests.rs` (known tag, defective payload, non-string
  type, duplicated `type` key resolving on its last occurrence, unmodeled tag
  verbatim), plus a streamed cell proving such a frame no longer fails the
  reply.

- Phase 7 — a failed Responses reply is the provider's response, and the two
  Responses decoders are pinned to fold one turn alike. A reply the provider
  fails mid-stream (`response.failed`, with or without a code) and a bare
  `error` event now raise a provider-response error with no status that
  preserves the payload the provider stated, instead of surfacing as an unknown
  item chunk (the bare event tripped a `KeyError` on the missing envelope).
  Alongside it, a parity spec derives each turn's unary body from its stream's
  terminal `response.completed` object, exactly as upstream does, and folds
  both: a text turn and a tool turn produce the same choice, usage, response
  id, message id and finish reason. Coverage:
  `spec/crig/providers/openai/responses_failure_spec.cr` (three cells of
  `responses_api/streaming/tests.rs`) and
  `spec/crig/providers/openai/responses_fold_parity_spec.cr` (the two
  `fold_alike` cells of `responses_api/wire/tests.rs`).

- Phase 7 — a ChatGPT unary call folds the codex event stream. The gateway
  answers every request with an event stream, so a unary reply is not a JSON
  document: the provider read one anyway and failed on the real shape. It now
  detects an event-stream body and folds it through the ported Responses
  decoder, which needed three pieces upstream has: **envelope repair** (the
  codex contract's replay frames omit `sequence_number`/`output_index`/
  `content_index`/`summary_index`, so `parse_streaming_choices` fills them with
  zero when asked — upstream `with_envelope_repair`), the **terminal record**
  (the stream's final choice now carries the `response.completed` payload, which
  a unary call captures as the turn's `raw`, unnormalized fields such as
  `service_tier` included), and the **unattributed-delta guard** (a fragment
  that names no item counts for every item, so a terminal restating it cannot
  state the same text twice — upstream `delta_delivered_text`).
  `ResponsesCompletionModel#completion_from_sse` folds the reply into the unary
  response it stands for. Coverage:
  `spec/crig/providers/chatgpt_streamed_reply_spec.cr` — the two recorded codex
  bodies of `responses_api/wire/tests.rs`'s
  `a_chatgpt_reply_captures_the_terminal_response_object_as_raw` (assembled
  output and empty output), asserting the raw round-trip, `service_tier`, the
  choice from the deltas, usage and the response id.

- Phase 7 — the ChatGPT dialect's request rules are pinned, and the provider
  compiles again. `providers/chatgpt` is upstream's Responses dialect
  (`openai_vendor!(DIALECT, "ChatGPT")` with `ResponsesContract::Codex` and
  `SystemInstructionsPlacement::AllInstructions`), but nothing had ever
  exercised its `completion`/`stream` path: it called a non-existent
  `InputItem#content`, mutated an immutable request, and kept a hand-rolled
  decode that no longer matched the ported Responses types — dead code that
  only compiled because no spec reached it. The dialect now applies its rules
  to the ported Responses request instead: every system message is lifted out
  of `input` into the top-level `instructions`
  (`SystemInstructionsPlacement::AllInstructions`), the gateway's own
  instructions lead the caller's without repeating them, and the request keeps
  only the codex parameter subset — no temperature, no `max_output_tokens`, no
  `top_p`, `store: false`, `include: ["reasoning.encrypted_content"]`, and
  `stream: true` whatever the caller asked for. Its `completion` folds through
  `CompletionResponsePayload#to_completion_response(provider: "chatgpt")` and
  its `stream` reuses the shared Responses stream decoder. The ported Responses
  request grew the immutable builders this needs (`with_instructions`,
  `with_temperature`, `with_max_output_tokens`, `with_additional_parameters`,
  and `AdditionalParameters#with_store`/`#ensure_encrypted_reasoning_include`),
  and the lifted instruction parts now join with a blank line as upstream does
  (`\n\n`, was `\n`). Coverage:
  `spec/crig/providers/chatgpt_dialect_spec.cr` — five cells of
  `responses_api/wire/tests.rs` read from the body the provider actually posts
  (codex parameter subset, always-stream, instructions merged ahead, not
  repeated, every system message lifted).

Earlier work (one line each; `git show <hash>` and the per-item checklist in
[`plans/v43.md`](./v43.md) carry the detail):

- `9b124b6` one streamed Responses text part per message item, with its own id
- `5830c25` tie a streamed Responses message item to its text by output slot
- `8182aa8` declining invalid-tool hooks and the unhandled-call policy
- `a859460` buffered recovered-turn suppression and run/stream repair parity
- `1d0c69a` streamed reasoning- and tool-call-delta dispatch
- `9726fda` streamed turn driver and malformed-input recovery
- `4ffe4eb` Hugging Face on the v0.43 wire (#2538)
- `248690e` Copilot's Chat half on the v0.43 wire (#2538)
- `eeaac8e` Together on the v0.43 wire (#2538)
- `4be40de` Xiaomi MiMo on the v0.43 wire (#2538)
- `04abba0` Z.AI on the v0.43 wire (#2538)
- `5a1f597` MiniMax on the v0.43 wire (#2538)
- `504efd8` Moonshot on the v0.43 wire (#2538)
- `4957405` Azure on the v0.43 wire (#2538)
- `0803d77` Doubleword on the v0.43 wire (#2538)
- `f9c5d7c` Hyperbolic on the v0.43 wire (#2538)
- `caae5f7` Perplexity on the v0.43 wire (#2538)
- `7d1cc9f` Groq streaming on the v0.43 wire (#2538)
- `bacf475` Groq unary completion on the v0.43 wire (#2538)
- `ba22fe6` Chat streaming on the v0.43 wire (#2538)
- `decc07c` Chat unary completion on the v0.43 wire (#2538)
- `cbd1cf4` model label handle (upstream #2419)
- `27ebe3f` bundled HTTP client behind HttpClientExt (#2538)
- `1d05e21` driver HTTP transport over any HttpClientExt (#2538, #2613)
- `dc6b724` Chat wire llama.cpp, Moonshot and Hugging Face rewrites (#2538)
- `8000683` Chat wire plain-text history rewrites (#2538)
- `41ee78f` Chat wire OpenRouter body rewrite (#2538)
- `1a67461` Chat wire DeepSeek body rewrite (#2538)
- `3344e09` Chat wire Mistral body rewrite (#2538)
- `7359621` Chat wire dialect rewrites, starting with Groq (#2538, #1890)
- `2f2988d` OpenAI Chat wire encode (#2538, #2617)
- `0e44b6a` OpenAI Chat streamed terminal record (#2538, #2617, #2631)
- `7eac9ff` OpenAI Chat unary replies (#2538, #2617)
- `6e7c929` streamed invalid-tool recovery (#2447)
- `377439f` Chat stream reasoning details and signatures (#2538, #2617)
- `1e006d0` OpenAI Chat stream decoder over the v0.43 wire (#2538, #2617)
- `5c0edf7` relayed completion stream (upstream #2538)
- `d068144` buffered pending-call writer (upstream #2538, #2617)
- `d3a48d7` completion operation fold and writer (upstream #2538)
- `9718434` relay-front reasoning issuers (upstream #2580)
- `a5dc2ed` OpenRouter request-side reasoning replay (upstream #2580)
- `e458027` OpenRouter upstream reasoning family (upstream #2580)
- `1ecb0a4` Responses input reasoning item text content and signature (upstream #2269, #2532)
- `a995521` OpenAI Chat sealed-reasoning wiring (upstream #2580)
- `1d26fd4` Cohere sealed-reasoning wiring (upstream #2580)
- `4eaa077` Ollama sealed-reasoning wiring (upstream #2580)
- `dba74d1` Gemini sealed-reasoning wiring (upstream #2580)
- `98aa2b6` Anthropic sealed-reasoning wiring (upstream #2580)
- `404f3ee` sealed reasoning message wiring and replay scope (upstream #2578, #2580)
- `76f7e05` request-local tool-id spelling WireIds (upstream #2613, #2617)
- `14b906b` operation request validation boundary (upstream #2538)
- `0f40ad9` streaming driver Streamed and Model#stream (upstream #2538, #2613)
- `08ec753` transport reply vocabulary and unary Model (upstream #2538, #2613)
- `7cb9679` Wire contract and frame-fed driver core (upstream #2538, #2613)
- `49e63b6` wire reply-decode core and Json decoder (upstream #2538, #2613)
- `50d4d07` wire model data vocabulary (upstream #2538, #2613)
- `51cd013` Copilot editor-identity headers and vision gate (upstream #2632)
- `6e93b7b` surface in-band OpenAI-compatible SSE error envelopes (upstream #2258-B6)
- `8fe4d68` reasoning provenance primitives (upstream #2578, #2580)
- `c6e0e6f` lenient OpenAI Responses metadata decode (upstream #2483, #2493, #2531)
- `43dcc73` map OpenAI-compatible model_length finish reason (upstream #2613)
- `745c430` public OpenAI CompatibleEmbeddingResponse (upstream #2613)
- `6e39e89` OpenAI Chat plain-text history helpers (upstream #2613)
- `afce87d` OpenAI Chat system messages and document placement (upstream #2613)
- `74c05c0` drop OpenAI Chat tool_choice with no tools (upstream #2613)
- `e58f1f3` retain OpenAI Chat service_tier (upstream #2613)
- `aa9833a` OpenAI Chat document file content parts (upstream #2613)
- `2d80ccb` OpenAI Chat truncated tool-call recovery (upstream #2532)
- `a43201b` OpenAI Chat response_format deferral with tools (upstream #2613)
- `e67eb89` OpenAI Chat image tool-result gate (upstream #2613)
- `3c86f7b` OpenAI transcription usage normalization (upstream #2385)
- `a95d546` OpenAI streamed tool-call eviction rule (upstream #2617)
- `e8fde04` ToolExecutionError debug redaction (upstream #2589)
- `2f583e2` Observe::SseTail bounded SSE tail counting (upstream #2502)
- `5081128` ToolOutput debug redaction (upstream #2589)
- `7580ece` RunId counter and ConversationId (upstream #2419)
- `bbd12fe` classifier composition helpers classify_with_repair/classify_or (upstream #2617, #2258)
- `aeb6ac2` v0.43 model listing corpus and ModelInfo max_output_tokens (upstream #2613)
- `6a00228` Wire::Encoded and Body redaction (upstream #2613, #2546)
- `7742376` Wire::Secret redacted credential (upstream #2613, #2546)
- `a4b577e` shared wire frame classifier and WireEvent triage (upstream #2617, #2258)

### Current focus

- **Phase 2 is functionally complete for the shared layer, with the completion
  operation, its full writer, and the non-completion operations.** Landed: wire
  data vocabulary
  (`Mode`/`Flow`/`Reply`/`Capabilities`/`Descriptor`/`Call` +
  `ProviderCapabilities`/`GenAiOperation`), `Operation`/`Fold`/`Whole`/
  `Shared`/`Out`/`Decoder`/`Json`, the `Wire` contract + frame-fed `Driver`,
  `Exchange`/`Opened`/`Opening`/`Transport`, `Driver::Model` (`call` + `stream`
  with `Streaming::Streamed`), `Operation#validate`/`Wire::RequestError`,
  `Operation::Completion` (`Finish`, `Turn`, `Seal`, `IfMalformed`,
  `MalformedToolInput`, the buffered pending-call family, `CallFragment`,
  `Pending`, `DuplicateCallId`) with `Streamed#partial`/`message_id`/
  `reasoning_issuer`, the relayed completion stream (`Relayed`,
  `Streamed#into_relay`, `RelayedStream.relay`), the non-completion operations
  (`Operation::Embedding` + `Embedded`, `Operation::ModelListing` +
  `ModelPage`, `Stamp`, `Driver.follow_cursors`, `Driver::Model#list`), and the
  HTTP transport
  (`Driver::HttpTransport` over any `HttpClientExt`: headers, the
  content-type check, request ids, framing, and the status/headers a failure
  keeps), plus the status-only `Verify` operation (its decoder accepts any
  body, including an empty one, and the OpenAI family's credential wire refuses
  a dialect that would have to spend tokens) and `Rerank` (its request and
  response, the stamping fold, and the OpenAI family's wire with the dialect's
  batch limit and score-key aliases). The `Encoded` observation projector hooks
  and the observing transport move with Phase 6 because they need the observe
  adapter's `ObservationSink`; only the `Traced` fold remains.
- **Phase 5 provider wiring is done** for Anthropic, Gemini, Ollama, Cohere,
  OpenAI Chat, OpenRouter, and the relay fronts (DeepSeek, Moonshot, Azure,
  Groq, Hyperbolic, Doubleword, Minimax, Z.AI, Xiaomi MiMo, Copilot,
  Perplexity, Together) — decode attribution + request-side replay. Reasoning
  is a value plus `reasoning_issuer` (not a Rust `Sealed<T>`); unsealed
  reasoning (issuer nil) never replays.
- **Phase 7** gained `WireIds`, the Responses input reasoning item, the OpenAI
  Chat decoder on the v0.43 wire (streamed chunks and whole `chat.completion`
  bodies through one state machine, bare-string gateways included), and the
  run-level streamed invalid-tool recovery (upstream #2447) — a mid-stream call
  with non-JSON arguments now carries a typed `MalformedArguments` reason and
  resolves through fail/retry/repair/skip with partial-turn rollback. The Chat
  wire is now complete for requests and replies: the decoder folds both reply
  shapes and records the streamed terminal `raw`, and `Chat::ChatWire` encodes
  requests (mode-driven stream flags, the dialect's output cap, reasoning
  scoping, file-id refusal) and applies the dialect's typed rewrite
  (`BodyRewrite`: the `additional_params.tools` split, Groq's native-tool fold
  plus reasoning strip, Mistral's tool-choice/content/assistant-schema
  rewrite, DeepSeek's content flattening/call indexing/forced-choice
  suppression, OpenRouter's reasoning respelling/image-hint drop/prompt-cache
  boundary, the plain-text Mira/Perplexity/Hyperbolic history branches,
  llama.cpp's and Moonshot's tool-choice refusals and Moonshot's steering
  turn, and the Hugging Face router's `SubRoute` model qualification). It also
  addresses the model in the URL for Azure (`Chat::Routing::AzureDeployment`
  plus `ChatWire#api_version`: `{endpoint}/openai/deployments/{deployment}
  {path}?api-version=…`). The Chat wire is therefore complete on both sides, and
  the provider models have followed it one by one: OpenAI Chat, Groq,
  Perplexity, Hyperbolic, Doubleword, Azure, Moonshot, MiniMax, Z.AI, Xiaomi
  MiMo, Together, Copilot (Chat half) and Hugging Face now drive it in both
  modes. **Every OpenAI-compatible provider model is on the wire**, and the
  run surface is complete: `AgentRunner#stream` drives `model.stream`, a
  streamed call with non-JSON arguments resolves through the same invalid-tool
  recovery as an unknown name, mid-reply, without ending the run, the surface
  forwards the model's reasoning fragments and each validated call's whole
  arguments after observing them through the hook stack, both drivers suppress
  the per-turn hooks for a recovered turn and agree on the history they build,
  and an invalid-tool hook can decline so the runner's policy decides. The
  Responses *decoding* is complete too — unary/streamed fold parity, codex
  envelope repair, the terminal record as `raw`, an unmodeled content part as a
  no-op, a failed chunk as the provider's response, and a reasoning item's
  visible text and signature — and the ChatGPT provider applies its dialect's
  request rules through the Responses wire and folds the codex event stream
  through its decoder. The Responses wire is now complete on both sides: its
  descriptor, its encoder, its decoder (slices 1 and 2) and its dialect
  configuration (slice 3 — `Wire::Dialect`/`Wire::Dialects` plus the storable
  `OpenAIConfig` the ChatGPT client now builds its wire from), with the ChatGPT
  provider driving it in both modes. What is left of Phase 7 is the non-chat
  routes, which Phase 2's non-completion operations now unblock (see
  [Pick up here](#pick-up-here-next-session)).

### Next up (ordered candidates)

1. **Phase 4 — retire `CompletionError` (the last stand-in).** Every other
   error surface has landed (unified type, report, transport, verdicts, encode
   classification, wire/writer stand-ins, embedding boundaries), so the only
   failure family left is `Crig::Completion::CompletionError`: 440 references
   in `src/` and 149 across ~60 spec files, ending with the type deleted,
   `PromptError#/StreamingError#completion_error` typed `ProviderError`, and
   `AgentRunner#retryable_provider_failure?` gone.
   **The recipe, the ordered slices and the gotchas are written out in
   [`plans/v43.md`](./v43.md)'s stand-in item ("Retiring `CompletionError`") —
   read those before touching a raise site.** Slice order, one commit each:
   1. ~~the compatible adapters' tail (≈23 refs: copilot, groq, hyperbolic,
      mira, deepseek)~~ — **landed** at `8d8b7e3` (plus the shared completion
      helper); `spec/crig/providers/compatible_error_boundaries_spec.cr`;
   2. the OpenAI family (≈167 refs: Chat, Responses API, websocket, xAI, the
      Chat stream decoder), which retires the compatible-SSE divergence and
      flips the `completion_error` field types — the file list, measured ref
      counts and the coupled changes are in
      [Pick up here](#pick-up-here-next-session);
   3. Gemini (69);
   4. OpenRouter (45);
   5. the non-chat legacy families one at a time: Anthropic (23), Cohere (26),
      Ollama (25), Mistral (24);
   6. the final cut: delete the type, the bridge, and
      `spec/crig/completion/error_spec.cr`'s coverage of it.
   After that, in any order: the tool/memory report conversions
   (`ErrorReport.from(ToolExecutionError)`/`from(MemoryError)` and the
   `ErrorKind::Tool` payload) under the tool-surface item, the error-taxonomy
   specs, and credential redaction.
2. **Phase 6 — observation projector/slot hooks and GenAI spans.** `Encoded`
   still lacks `with_projection`/`with_analysis_only` because they need the
   observe adapter's `ObservationSink`, which belongs with the telemetry work.
3. **Phase 5 — remaining provenance work.** The signature-slot round-trip
   specs behind upstream `Sealed<Reasoning>` (the model label is ported).
4. **The three known gaps** recorded under
   [Pick up here](#pick-up-here-next-session) (the flushed-call-before-error
   interrupt, `SummaryPartChunkPart`'s missing content-part treatment, and the
   wires not being serializable) — small, independent, each with its cell.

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

### Gate baseline

```bash
crystal tool format --check src spec   # must be clean
ameba src spec                         # 309 files, 0 failures (~10 min first compile)
crystal spec                           # 3001 examples, 0 failures, 0 errors
```

Last green at the non-chat-families commits (`b50be6b`).
`ameba` and `crystal spec` compile the whole project; give them long timeouts.
Under heavy machine load a full `crystal spec` can stall for 30+ minutes
without printing (load average 60+); it is not a failure until a re-run under a
calmer machine fails.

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
| 2 | Wire model and transport ownership | in progress — framing, the frame classifier, `Secret`, `Encoded`/`Body`, the model-listing corpus, the `wire.rs` data-model vocabulary, the synchronous reply-decode core, the `Wire` contract plus the frame-fed `Driver`, the transport reply vocabulary (`Exchange`/`Opened`/`Opening`/`Transport`), `Driver::Model` (`call` + `stream` with `Streaming::Streamed`), request validation (`Operation#validate`/`Wire::RequestError`), the completion operation (`Completion`/`Finish`/`Turn` + `Streamed#partial`/`message_id`/`reasoning_issuer`), the buffered pending-call writer (`CallFragment`/`Pending`/`call_fragment`/`announce_pending`/`decorate_pending(_at)`/`pending_*`/`close_pending`/`drop_pending`/`DuplicateCallId`), the relayed completion stream (`Relayed`/`Streamed#into_relay`/`RelayedStream.relay`), the non-completion operations (`Embedding`/`Embedded`/`Stamp`, `ModelListing`/`ModelPage`/`Driver.follow_cursors`/`Driver::Model#list`), and the OpenAI Chat stream decoder (`Thoughts` + `OpenAI::Wire::Chat`), the HTTP transport (`Driver::HttpTransport` over any `HttpClientExt`), and the bundled client (`HttpClient::Native` over Crystal's `HTTP::Client`, with `ChatWire` + `Driver::Model` proven end to end over a real socket) are done; the `Encoded` observation projector hooks and the observing transport are Phase 6, `Verify`/`Rerank`/`Traced` are pending — which is what leaves the dialect table's rerank-limit policy unported (the per-dialect embedding width/limit policy landed with `Wire::Embeddings`) — and the unary failure enrichment is pending |
| 3 | Client collapse to `Provider` + `Has*` | not started |
| 4 | Operations and unified errors | in progress — `ToolOutput`/`ToolExecutionError` debug redaction, the unified operation error (`Crig::ProviderError`, `Crig::ErrorKind`, `Crig::ErrorReport`, the retry/transient tables, the report goldens), the transport's failures on the unified type, `Model#verify`'s credential verdict, a failed listing page's provider/path, the relay's report with `PromptError::Report`, the request-error classification (`EncodeError` on every encode path), the wire/writer stand-ins, the embedding boundaries (width/count/usage refusals, no `EmbeddingError` translation), and **every adapter family off `CompletionError`** (compatible tail, OpenAI Responses + Chat/xAI, Gemini, OpenRouter, Ollama, Mistral, Cohere, Anthropic) are done; what is left is the final cut (delete the type, its last eight raise sites and the retry bridge), the `Verify` credential verdict, the tool/memory report conversions, modality builders, credential redaction, and the error-taxonomy specs |
| 5 | Transcripts, ids, reasoning provenance | in progress — counter/newtype ids, the transcript validator, the reasoning-provenance primitives (`Issuer`, `SealedReasoning`, `Reasoning#sealed`, the OpenAI-family issuer helpers), the sealed-reasoning message wiring plus `replayable_to`/`replays_to`, and the Anthropic, Gemini, Ollama, Cohere, OpenAI Chat, OpenRouter, and relay-front encoders (decode attribution and request-side replay) are done; the model label (`ModelRef`) is done and the signature-slot round-trip specs are pending |
| 6 | Observe scrub and telemetry spans | in progress — scrub helpers and `SseTail` are done; GenAI spans and telemetry tests are pending |
| 7 | OpenAI-family wire parity | complete — the provider-model half, the run surface, the Responses decoding and the Responses wire's descriptor/encoder are complete (every OpenAI-compatible provider model rides `ChatWire`; the buffered and streamed drivers agree on what the hooks see; the Responses decoders fold alike, repair codex envelopes, capture the terminal record as `raw`, skip unmodeled parts and invented frames, fail on corrupt or provider-failed frames, and keep a reasoning item's visible text and signature; the ChatGPT dialect applies its request rules through the Responses wire and folds the codex stream through its decoder; the Responses wire is complete in all three slices — descriptor, encoder, decoder and now the `OpenAiWire` dialect configuration, which states every dialect's identity and policy as data and rebuilds either wire from a storable `OpenAIConfig`). Its last piece — Copilot's non-chat routes — landed too: embeddings through the shared wire with the editor envelope, and a catalogue wire of its own for `vendor`/`capabilities.type`. Phase 7 is complete |
| 8 | Gemini caching and usage mapping | in progress — cached-content request types/client/status triage, listing ceiling, and the usage mappings are done; automatic caching enablement and fixture specs are pending |
| 9 | Anthropic, Cohere, remaining providers | in progress — model families, mid-conversation placement, and rejection-of-forced-tool-choice are done; streaming/tool/citation/cache semantics, the Cohere/VoyageAI/Doubleword/HuggingFace/Mistral/Venice deltas, `typesafeai`, and removals are pending |
| 10 | Vector stores, embeddings, loaders | in progress — distance determinism, in-memory-store fixes, image helpers, and the EPUB strip-XML port are done; WASM bounds, the builder/request/LSH diffs, embedding/loader changes, and the new store tests are pending |
| 11 | Media modalities | in progress — the audio/image/transcription builder fixes are done; provider-response normalization and the remaining builder specs are pending |
| 12 | Non-core crate splits and ECS scope | in progress — the `rig-cassette` decision is recorded and revised: its replay half is ported as `Crig::Cassette` in `spec/support/` and complete (slices A–C: the engine, the recorded unary/stream `fold_both`, terminal-record and request-encoding cells, and the `truncated_turn_matrix` with `Cassette.matrix` selection, multi-document reads and the partial-read verify; read from the pinned corpora, no shard); the effect-log/ECS/bedrock halves and the remaining packaging decisions are pending |
| 13 | Corpus, inventory, release gate | not started |

## Session continuity

`plans/parity.md` (this file) is the single source of truth for where we are;
do not re-derive state from git history. At the start of every session:

1. Read [Pick up here](#pick-up-here-next-session) first: it names the next
   feature and the slice to start with, the files and seams that already exist,
   the cells to port first, and the small known gaps found but not yet fixed.
   Then skim **Next up**, **Last landed** and the **Crystal porting gotchas**.
   Open [`plans/v43.md`](./v43.md) for that item: its first unchecked leaf is not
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
`plans/v43.md`, naming the upstream reference, the source file that stands in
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
- **Crates**: `crates/rig-core` (v0.43.0 also splits out `rig-agent` and satellites tracked in Phase 12)
- **Pinned upstream**: `654567eb64274fca00cab86cdd32c86b9913769e` (rig-core v0.43.0); previous baseline `d5a34986a1ad57f1e9c5984b82f8d7438ffc717e` (v0.42.0)
- **Crystal release target**: `v0.43.0` (in progress); the v0.42.0 baseline is fully reconciled (3,024 ported, 289 intentional divergences, 2 partial mappings).

## Remaining Gaps

- `rust_source_parity.tsv` (2089 items) and `rust_test_parity.tsv` (1226 items) are regenerated against the v0.42.0 layout; the curated `rust_port_inventory.tsv` reconciles all 3,315 upstream items with explicit implementation or divergence evidence.
- Upstream `rig-core` test parity not yet re-verified via `cargo test` side-by-side (adversarial harness available)

## Companion Crates Ported

| Crate | Status | Crystal Location |
|-------|--------|-----------------|
| `rig-memory` | ✅ Complete | `src/crig/memory.cr`, `src/crig/memory/policies.cr` |
| `rig-vectorize` | ✅ Complete | `src/crig/vector_store/vectorize.cr` |
| Others | ⬜ (separate repos) | — |

