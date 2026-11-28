# Landed feature history — part 9

**Status: archived snapshot (2026-11-28).** Historical figures and next steps
are preserved as recorded; resume only from [the live roadmap](../../parity.md).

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
