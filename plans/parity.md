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
| [`plans/v43.md`](./v43.md) | v0.43.0 checklist, per item | **in progress — work here next**: **Next up #1** below, currently **Copilot onto the wire** (the first unchecked *leaf* in the file is the malformed-input driver, which is Next up #2 — do not start there) |
| [`plans/parity/v43-active.md`](./parity/v43-active.md) | v0.43.0 phase status roll-up + exit conditions | **in progress** (the same phase as above) |
| [`plans/parity/v42-historical.md`](./parity/v42-historical.md) | v0.42.0 plan, all phases | complete — closed, do not restart |
| [`plans/parity/v41-and-earlier.md`](./parity/v41-and-earlier.md) | v0.41.0 – v0.39.0 plans | complete — closed |
| [`plans/v43_phase_0_triage.md`](./v43_phase_0_triage.md) | v0.43.0 delta triage detail (Phase 0) | complete |

Only one phase is live at a time. Resume from **Next up** here, take the item in
`plans/v43.md`, and refresh this file's **Where we are** block plus the
`plans/parity/v43-active.md` phase row when the item or phase lands.

### Last landed (newest first; full history in `git log --oneline`)

- Phase 7 — Together on the wire (upstream #2538): both modes drive `ChatWire`
  with the new `Quirks.together`, the first of the remaining group whose
  upstream dialect differs from the baseline
  (`providers::openai::wire::TOGETHER`): structured output is per model, so an
  `output_schema` is never sent as `response_format`, and the chat path is
  `/v1/chat/completions` because the API base URL is the **bare host**
  (`https://api.together.xyz`) — `HttpClient.origin` splits host from path, so
  the wire still posts the dialect's path. A specific tool choice reaches the
  endpoint as `{"type":"function","function":{"name":…}}` (a multi-name choice
  raises the shared "exactly one specific tool" error), a function entry in
  `additional_params.tools` joins the typed tools while a native entry stays a
  pass-through parameter, the body keeps the legacy `max_tokens` cap and no
  `stream` key unary, and a stream ends with the folded terminal record and the
  chunk id. Together's typed request class, its `ToolChoice`/
  `ToolChoiceFunctionKind`, `raw_function_tool` and the `StreamingProfile` SSE
  profile are deleted; the embedding model and the `ApiResponse`/`post_json`
  client surface it uses stay. Coverage:
  `spec/crig/providers/together_wire_model_spec.cr` (path + legacy cap + forced
  single tool + no `response_format` + no `stream` key, the exactly-one refusal,
  the `additional_params.tools` split, issuer-scoped reasoning replay, streamed
  terminal record and message id) plus `spec/crig/providers/together_main_spec.cr`,
  whose typed-request cells now encode through `ChatWire`. Remaining: Copilot
  and Hugging Face (still hand-posting despite its ported rewrite).
- Phase 7 — Xiaomi MiMo on the wire (upstream #2538): both modes drive
  `ChatWire` with `Quirks.compatible`, because upstream's
  `openai_vendor!(openai::wire::XIAOMIMIMO, "Xiaomi MiMo")` dialect is
  `Dialect::gateway("xiaomimimo", "https://api.xiaomimimo.com/v1",
  "XIAOMI_MIMO_API_KEY")` with **no** quirk of its own. A specific tool choice
  now reaches the endpoint as `{"type":"function","function":{"name":…}}`
  instead of being refused locally, `required` stays `required`, the body keeps
  the legacy `max_tokens` cap and no `stream` key unary, reasoning replays only
  for the `xiaomimimo` issuer, and a stream ends with the folded terminal record
  and the chunk id. The credential is now the dialect's `Auth::Bearer` — the
  legacy client spelled the same key as an `api-key` header, which upstream does
  not. `Client.from_env` also honors upstream's `base_url_env`,
  `XIAOMI_MIMO_API_BASE`. Xiaomi MiMo's typed request class, its `ToolChoice`
  enum, `ApiResponse`/`ApiErrorResponse`, the
  `parse_streaming_choices`/`append_*`/`parse_json_or_string` family and the
  client's `post_json`/`build_uri` are deleted — the Anthropic-compatible half
  stays. Coverage: `spec/crig/providers/xiaomimimo_wire_model_spec.cr` (shared
  body + forced single tool + legacy cap + no `stream` key + bearer credential,
  `required` preserved, issuer-scoped reasoning replay, streamed terminal record
  and message id, and the two `from_env` base-URL cells). `FakeOpenAIChatServer`
  now records the headers each request carried. Remaining: Together, Copilot,
  and Hugging Face (still hand-posting despite its ported rewrite).
- Phase 7 — Z.AI on the wire (upstream #2538): both modes drive `ChatWire`
  with `Quirks.compatible`, because upstream's
  `openai_vendor!(openai::wire::ZAI, "Z.AI")` dialect is
  `Dialect::gateway("zai", "https://api.z.ai/api/paas/v4", "ZAI_API_KEY")` with
  **no** quirk of its own — and `ZAI_CODING` is the same dialect at
  `/api/coding/paas/v4`, so whichever base URL the client holds (general,
  coding, or the `ZAI_API_BASE` override) is the only difference between the
  two endpoints. A specific tool choice now reaches the endpoint as
  `{"type":"function","function":{"name":…}}` instead of being refused locally,
  `required` stays `required`, the body keeps the legacy `max_tokens` cap and no
  `stream` key unary, reasoning replays only for the `zai` issuer, and a stream
  ends with the folded terminal record and the chunk id. Z.AI's typed request
  class, its `ToolChoice` enum, `ApiResponse`/`ApiErrorResponse`, the
  `parse_streaming_choices`/`append_*`/`parse_json_or_string` family and the
  client's `post_json`/`build_uri` are deleted — the Anthropic-compatible half
  stays. Coverage: `spec/crig/providers/zai_wire_model_spec.cr` (shared body +
  forced single tool + legacy cap + no `stream` key, `required` preserved,
  issuer-scoped reasoning replay, streamed terminal record and message id).
  Remaining: Xiaomi MiMo, Together, Copilot, and Hugging Face (still
  hand-posting despite its ported rewrite).
- Phase 7 — MiniMax on the wire (upstream #2538): both modes drive `ChatWire`
  with `Quirks.compatible`, because upstream's
  `openai_vendor!(openai::wire::MINIMAX, …)` dialect is
  `Dialect::gateway("minimax", "https://api.minimax.io/v1", …)` with **no**
  quirk of its own. A specific tool choice now reaches the endpoint as
  `{"type":"function","function":{"name":…}}` instead of being refused locally
  ("Provider doesn't support only using specific tools" is gone), the body keeps
  the legacy `max_tokens` cap and no `stream` key unary, a tool call whose
  `arguments` arrive as a JSON **object** decodes (the legacy parser's
  `parse_json_or_string` behaviour is the shared `parse_tool_call`), reasoning
  replays only for the `minimax` issuer, and a stream ends with the folded
  terminal record and the chunk id. MiniMax's typed request class, its
  `ToolChoice` enum, `ApiResponse`/`ApiErrorResponse`, the hand-rolled
  `parse_streaming_choices`/`append_*`/`parse_json_or_string` family and the
  client's `post_json`/`build_uri` are deleted — the Anthropic-compatible half
  stays. Coverage: `spec/crig/providers/minimax_wire_model_spec.cr` (shared body
  + forced single tool + legacy cap + no `stream` key, object-shaped arguments,
  issuer-scoped reasoning replay, streamed terminal record and message id).
  Remaining: Z.AI, Xiaomi MiMo, Together, Copilot, and Hugging Face (still
  hand-posting despite its ported rewrite).
- Phase 7 — Moonshot on the wire (upstream #2538): both modes drive
  `ChatWire` with `Quirks.moonshot` (no `json_schema` response formats, and
  `BodyRewrite::Moonshot` steering `required` with the extra user turn
  `"Please select a tool to handle the current issue."` while refusing a
  specific-function choice before anything is sent), so the shared body carries
  the legacy `max_tokens` cap Moonshot keeps and a stream ends with the folded
  terminal record and the chunk id. Moonshot's typed request class (with its
  duplicate refusal/steering), its `ToolChoice` enum, the `StreamingProfile`
  SSE parser and the unused `ApiResponse`/`MoonshotError` envelopes are deleted
  — the Anthropic-compatible half of the file stays. Reasoning replay keeps the
  dialect's issuer scope (`moonshot` only), now through
  `OpenAIRequestParams#replay_issuers`. Coverage:
  `spec/crig/providers/moonshot_wire_model_spec.cr` (steering + legacy cap +
  shared body + no `stream` key, refusal with nothing sent, issuer-scoped
  reasoning replay, streamed terminal record and message id); the provider
  spec's remaining cells now encode through `ChatWire`, and the steering /
  refusal characterization stays in
  `spec/crig/providers/openai/wire/chat_dialect_rewrite_spec.cr`. Remaining:
  MiniMax, Z.AI, Xiaomi MiMo, Together, Copilot, and Hugging Face (still
  hand-posting despite its ported rewrite).
- Phase 7 — Azure on the wire (upstream #2538): both modes drive `ChatWire`
  with `Quirks.azure` — the first dialect with **deployment routing**, so the
  wire grew real `Routing` (`Path`/`AzureDeployment`) and an `api_version`:
  the target is `{endpoint}/openai/deployments/{deployment}/chat/completions?
  api-version=…`, the deployment is the handle's model (a per-request model
  override changes the body but never the endpoint, as upstream documents), and
  the credential stays a caller header (`api-key` or an Entra bearer). Azure's
  typed request class and its streaming parser are deleted — the legacy
  `stream` did not even compile (`chunk.response`), which the wire removes.
  Coverage: `spec/crig/providers/azure_wire_model_spec.cr` (deployment target
  and `api-version`, body without `stream`, provider `azure.openai`, pinned
  deployment under an override, both credentials, streamed terminal record).
  Remaining: Moonshot, MiniMax, Z.AI, Xiaomi MiMo, Together, Copilot, and
  Hugging Face (still hand-posting despite its ported rewrite).
- Phase 7 — Doubleword on the wire (upstream #2538): both modes drive
  `ChatWire` with `Quirks.doubleword` (the baseline dialect whose only
  deviation is the untrustworthy reasoning count), so a tool turn and a
  **forced single tool choice** reach the endpoint the way the shared wire
  spells them instead of being refused locally, a unary body carries no
  `stream` key, and a stream ends with the folded terminal record and the
  chunk id. Doubleword's typed request class (with its local
  specific-choice refusal and hand-rolled body serializer), its streaming
  envelope and its unused `ApiResponse` envelope are deleted. Coverage:
  `spec/crig/providers/doubleword_wire_model_spec.cr`; the usage spec now
  asserts the dialect's quirk through the wire's terminal record. Remaining:
  Azure, Moonshot, MiniMax, Z.AI, Xiaomi MiMo, Together, Copilot.
- `f9c5d7c` Phase 7 — Hyperbolic on the wire (upstream #2538): both modes drive
  `ChatWire` with `Quirks.hyperbolic` (no tools or structured output, and the
  plain-text rewrite that strips tool-exchange remnants), so a tool turn never
  reaches the endpoint, a unary reply folds through the same decoder (its
  `raw` and reasoning included), and a stream carries the folded terminal
  record and message id. Hyperbolic's typed request class and hand-rolled SSE
  parser are deleted (`ApiResponse` stays for its image/audio endpoints).
  Coverage: `spec/crig/providers/hyperbolic_wire_model_spec.cr`. Remaining:
  Azure, Doubleword, Moonshot, MiniMax, Z.AI, Xiaomi MiMo, Together, Copilot.
- `caae5f7` Phase 7 — Perplexity on the wire (upstream #2538): both modes drive
  `ChatWire` with `Quirks.perplexity` (plain-text history with same-role turns
  merged, no tools/structured output, no usage chunk), so a preamble travels
  as a `system` message, a unary body carries no `stream` key, a refusal keeps
  the transport's status/headers, and a stream ends with the folded terminal
  record and message id. The plain-text sanitizer now also turns Crystal's
  bare one-part system block into the string upstream's array flattening
  produces. Perplexity's own streaming chunk types, SSE parser and `ApiResponse`
  envelope are deleted; its typed message/request structs stay for their
  characterization cells. Coverage:
  `spec/crig/providers/perplexity_wire_model_spec.cr`. The remaining
  providers are Azure, Hyperbolic, Doubleword, Moonshot, MiniMax, Z.AI, Xiaomi
  MiMo, Together and Copilot.
- `7d1cc9f` Phase 7 — Groq streaming on the wire (upstream #2538): `stream` drives the
  same `ChatWire` as the unary path and presents `WireChoices` (Groq's
  streamed `reasoning` key included), so a streamed turn now carries the
  folded terminal record (usage, finish reason, response id) the legacy parser
  never produced, the chunk id as the message id, and one assembled tool call
  at close. Groq's own streaming envelope, its SSE parser, and its unused
  `ApiResponse` are deleted. Coverage:
  `spec/crig/providers/groq_wire_stream_spec.cr`. The other
  OpenAI-compatible providers remain.
- `bacf475` Phase 7 — Groq unary completion on the wire (upstream #2538): the Groq model
  now builds a `ChatWire` with `Quirks.groq` (legacy output cap, the
  compound-tool/reasoning body rewrite) and drives
  `Driver::Model` + `HttpTransport(Native)`, so a unary turn folds through the
  same decoder as a stream — hidden reasoning now reaches the choice — and a
  refusal keeps the transport's status, headers and request id. Its
  pass-through parameters are still validated before they travel, and the span
  records the folded response's identity and usage through the shared
  `Completion::WireResponseMetadata`. The host/path split moved into
  `HttpClient.origin`. Coverage: `spec/crig/providers/groq_wire_model_spec.cr`.
  Groq's streamed path and the other OpenAI-compatible providers remain.
- `ba22fe6` Phase 7 — Chat streaming on the wire (upstream #2538): `Crig::Streaming::
  WireChoices` bridges the wire's `StreamEvent` sequence into the
  `RawStreamingChoice` vocabulary the agent consumes — text and reasoning
  fragments one-to-one, a tool call announced whole when its part closes —
  and the folded turn supplies the terminal `StreamFinal` (the provider's own
  terminal record, not the last chunk), usage, and identity. The Chat model's
  `stream` now drives `ChatWire` + `Driver::Model`, and the hand-rolled SSE
  parsers are gone. The Chat decoder records the chunk id as the message id
  the streamed surface has always exposed. Coverage:
  `spec/crig/providers/openai/chat_wire_stream_spec.cr`; two SSE fixtures
  gained the blank line real servers send, and the Chat streaming cell now
  asserts the wire's whole-call vocabulary instead of legacy argument
  fragments. Retiring the legacy builders' duplicated rules and the client
  `post_json` paths remain.
- `decc07c` Phase 7 — Chat unary completion on the wire (upstream #2538): the Chat
  model's `completion` now builds a `ChatWire` for its flags and posts through
  `Driver::Model.new(wire, HttpTransport.new(Native.new(origin)))`, so a unary
  turn normalizes through the same decoder as the stream of the same turn —
  the hidden reasoning a unary reply carries now reaches the choice instead of
  being dropped — and a refused reply surfaces the transport's
  `CompletionError` with its status, body, headers, and request id. The span
  still records the folded response's identity and usage. Coverage:
  `spec/crig/providers/openai/chat_wire_model_spec.cr`. The streamed path's
  `Streamed#next_item` → `each_item` bridge and the legacy builders' retired
  rules remain.
- `cbd1cf4` Phase 5 — model label handle (upstream #2419): `Crig::Completion::ModelRef`
  persists as a bare string and compares by that label (`new`/`from`,
  `as_str`, `to_s`, `==` with a label or a `String`, ordering, transparent
  serde); Rust's `Arc<str>` wrapper has no Crystal counterpart because the GC
  already shares immutable strings. Upstream's consumers are the effect/serve
  layers, so the value is ported on its own. Coverage:
  `spec/crig/completion/model_ref_spec.cr`. The signature-slot round-trip
  specs remain in that phase.
- `27ebe3f` Phase 2/7 — bundled HTTP client (upstream `rig-reqwest`'s
  `ReqwestClient`, #2538): `Crig::HttpClient::Native` is Crystal's
  `HTTP::Client` behind the `HttpClientExt` contract, with a client-owned root
  (a wire names a path; an absolute target is sent as given) and read/connect
  timeouts. `send` and
  `send_multipart` read the reply whole and hand it back lazily — a multipart
  send advertises the form's own boundary, replacing any content type the wire
  set. `send_streaming` delivers status and headers first, then the body chunk
  by chunk (each copied out of the reused buffer). A non-success reply is the
  error carrying its status, body and headers; a socket failure is an instance
  error, so a provider verdict is distinguishable from a transport fault.
  Coverage: `spec/crig/http_client/native_spec.cr` (seven cells against a
  loopback `HTTP::Server`, including a streamed reply the server holds open
  until the client has read its first chunk) plus
  `spec/crig/providers/openai/wire/chat_wire_native_spec.cr`, the same
  `ChatWire` + `Driver::Model` turn over a real socket for a whole and a
  streamed reply. Divergences: a buffered send reads the whole body before
  handing it back, and a reply the reader abandons leaves the streamed pump
  waiting on its connection. The remaining switch work is the Chat model's
  `completion`/`stream` on `ChatWire` + `Driver::Model`.

- `1d05e21` Phase 2/7 — HTTP transport (upstream #2538, #2613):
  `Driver::HttpTransport(C)` wraps any `HttpClient::HttpClientExt` (upstream's
  blanket impl) and sends a wire's `Encoded` request as `WireFrame`s. It owns
  the content-type default and SSE `Accept` header, the SSE content-type check
  (relaxed only on request), the provider request id, the whole body as a
  unary reply's document, buffered and incremental framing, the non-200
  streamed rejection with its bounded body, and the status/headers/request-id a
  failure keeps; a multipart request cannot open a streamed reply, and a
  whole-framed reply is read as a unary one in either mode.
  `HttpClient::Error` now keeps the headers of the reply it reports.
  Coverage: `spec/crig/driver/http_transport_spec.cr` (19 cells against a
  recording client double) plus
  `spec/crig/providers/openai/wire/chat_wire_transport_spec.cr`, which drives
  `ChatWire` + `Driver::Model` + the transport end to end for a whole,
  streamed and rejected reply. Divergences: a frame cannot carry an error, so a
  mid-reply failure is raised by the frame iterator; observation (attempt
  slots, projection) is Phase 6. The remaining switch work is a real
  `HttpClientExt` over `OpenAI::Client` and moving the Chat model's
  `completion`/`stream` onto `ChatWire` + `Driver::Model`.

- `dc6b724` Phase 7 — Chat wire llama.cpp, Moonshot and Hugging Face rewrites
  (upstream #2538): `BodyRewrite::LlamaCpp`/`Moonshot`/`HuggingFaceRouter` with
  `Quirks.llamacpp`/`moonshot`/`huggingface`. llama.cpp refuses a
  specific-function tool choice with upstream's full message (the server takes
  only `auto`/`none`/`required` and silently treats anything else as `auto`);
  Moonshot refuses one too and coerces `required` to `auto` plus the steering
  user turn; the Hugging Face router qualifies the model for its sub-provider
  through the new `Wire::SubRoute` (an enum plus a `Custom` route: `slug`,
  idempotent Fireworks `model_identifier`, `serves_model_routed_endpoints?`).
  The typed Chat `ToolChoice` became a struct over a kind enum so it can carry
  a forced function name (upstream `ToolChoice::Function`); the shared
  conversion maps one specific name onto it and refuses any other count with
  upstream's "exactly one specific tool" error, which is what lets the two
  refusals be reachable at the wire boundary. Coverage:
  `spec/crig/providers/openai/wire/chat_dialect_rewrite_spec.cr`
  (characterization; upstream has no cassette for these branches). The client
  switch onto the wire is what remains of Phase 7's Chat work.
- `29f0c09` docs: make the Next up llama.cpp/Moonshot/Hugging Face item resumable

- `8000683` Phase 7 — Chat wire plain-text history rewrites (upstream #2538):
  `BodyRewrite::Mira`/`Perplexity`/`Hyperbolic` and their `Quirks` run the
  already-ported `sanitize_plain_text_history` over the body — tool messages
  dropped, assistant tool calls/reasoning removed, empty assistant turns
  dropped — differing where the dialects do: Mira strips names and flattens
  content arrays (and drops pass-through parameters), Perplexity flattens
  text-only arrays and merges same-role turns, Hyperbolic keeps content arrays
  for its vision models. Coverage:
  `spec/crig/providers/openai/wire/chat_plain_text_rewrite_spec.cr`. llama.cpp,
  Moonshot and Hugging Face plus the client switch remain.
- `41ee78f` Phase 7 — Chat wire OpenRouter rewrite (upstream #2538): `BodyRewrite::
  OpenRouter` and `Quirks.openrouter`; `OpenRouterBody` moves a replayed
  assistant turn's hidden reasoning from `reasoning_content` to OpenRouter's
  `reasoning` field, drops the image `detail` hint while keeping the URL, and
  — through the wire's new `prompt_caching` flag — marks the first system
  message with an ephemeral `cache_control` (string → one text block, array →
  last block, Crystal's bare block rebuilt into upstream's array). Other
  dialects are untouched. Coverage:
  `spec/crig/providers/openai/wire/chat_openrouter_rewrite_spec.cr`. The other
  dialects' rewrites and the client switch remain.
- `1a67461` Phase 7 — Chat wire DeepSeek rewrite (upstream #2538): `BodyRewrite::DeepSeek`
  and `Quirks.deepseek`; `DeepSeekBody` flattens message content to one string
  (assistant parts with no separator, other roles with a newline) only when
  every part is textual, fills `content: ""` on a tool-call-only assistant
  turn, indexes echoed tool calls, and suppresses a forced tool choice to an
  explicit null unless thinking is disabled — while keeping
  `reasoning_content`. Coverage:
  `spec/crig/providers/openai/wire/chat_deepseek_rewrite_spec.cr`. The other
  dialects' rewrites and the client switch remain.
- `3344e09` Phase 7 — Chat wire Mistral rewrite (upstream #2538): `BodyRewrite::Mistral`
  and `Quirks.mistral`; `MistralBody` (applied after the streaming parameters)
  spells a forced tool choice `any`, relaxes it beside a structured format,
  flattens text-only content to one string, converts mixed content to
  Mistral's own chunks (`text`/`image_url`/`input_audio`/`document_url`/`file`,
  inline PDFs becoming `document_url` with their name), refuses content
  Mistral has no chunk for instead of dropping it (rig#2290), and gives
  assistant turns `prefix: false` without `reasoning_content`. Coverage:
  `spec/crig/providers/openai/wire/chat_mistral_rewrite_spec.cr`. The other
  dialects' rewrites and the client switch remain.
- `7359621` Phase 7 — Chat wire dialect rewrites, starting with Groq (upstream #2538,
  #1890): a mixed `additional_params.tools` array now splits by shape — function
  entries merge into the typed tools, bare native entries stay behind — and
  `ChatWire#prepare` applies the dialect's typed rewrite before the body is
  built. `BodyRewrite` models `None` and Groq's `GroqCompoundTools` (native
  tools fold into `compound_custom.enabled_tools` as a set keyed by type, and
  assistant turns replay without `reasoning_content`, which Groq rejects while
  DeepSeek keeps it). Coverage:
  `spec/crig/providers/openai/wire/chat_body_rewrite_spec.cr`. The other
  dialects' rewrites and the client switch remain.
- `2f2988d` Phase 7 — OpenAI Chat wire `encode` (upstream #2538, #2617): `Chat::ChatWire`
  is the production wire (`describe`/`encode`/`decoder`). `encode` builds the
  body through the shared unary request types and the dialect's encode quirks,
  applies the output-cap spelling the dialect and resolved model call for,
  adds `stream`/`stream_options` only in streaming mode (preserving a caller's
  explicit options), scopes reasoning to the dialect's issuers, refuses a
  provider file id a dialect does not accept, and emits the request target,
  framing, route, request-id header, and bytes. `Quirks` gained the encode
  fields plus `Quirks.openai`/`groq`; `CompletionRequest#to_body` lets the
  dialect decide the cap. Coverage:
  `spec/crig/providers/openai/wire/chat_encode_spec.cr`. Dialect body rewrites
  and the legacy provider client's switch onto the wire remain.
- `0e44b6a` Phase 7 — OpenAI Chat streamed terminal `raw` (upstream #2538,
  #2617, #2631): a streamed reply now carries the provider's own terminal
  document as its `raw` — the usage as sent, the normalized finish reason,
  response id, model, provider-native `logprobs`, and envelope fields
  (`object`, `created`, `service_tier`, `system_fingerprint`, a gateway's
  nested `provider`) under a named `additional_params`. `ChatFrame` retains
  every unmodeled top-level key and the verbatim usage, `ChatChoice` keeps
  `logprobs`, `AdditionalParams.merge` deep-merges metadata across chunks, and
  `ChatDecoder#end_reply` writes the record (taking it, so a second end cannot
  duplicate it) while `StreamingCompletionResponse#into_finish` applies the
  dialect's `reliable_reasoning_count` quirk. A unary body or bare string
  records none. Coverage:
  `spec/crig/providers/openai/wire/chat_terminal_record_spec.cr`. The
  production Chat `encode` is what remains of that wire.
- `7eac9ff` Phase 7 — OpenAI Chat unary replies (upstream #2538, #2617): the
  whole `chat.completion` body and a gateway's bare-string reply now fold
  through the same decoder as the stream, so one turn has one normalization
  whichever shape the provider sends. `ChatEvent::Whole`/`BareText`, the
  tag-or-message `whole?` rule with `primary`, `ChatChoice#message`,
  `Quirks#accepts_bare_string_reply`/`Quirks.mira`,
  `Crig::Completion::EMPTY_RESPONSE_ERROR`, and
  `StreamDecoder#interpret_whole`/`#interpret_bare_text` (reasoning detail
  blocks first, joined text with the sibling-refusal fallback, tool calls
  buffered per position, and an empty turn kept only when its terminal
  truncated output). Coverage:
  `spec/crig/providers/openai/wire/chat_unary_body_spec.cr`. The terminal `raw`
  record and the production Chat `encode` are what remain of that wire.
- `6e7c929` Phase 7 — streamed invalid-tool recovery (upstream #2447): a
  streamed call that closes with non-JSON arguments now reaches the same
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
  `reasoning_issuer`, the relayed completion stream (`Relayed`,
  `Streamed#into_relay`, `RelayedStream.relay`), and the HTTP transport
  (`Driver::HttpTransport` over any `HttpClientExt`: headers, the
  content-type check, request ids, framing, and the status/headers a failure
  keeps). The completion writer is now complete; the `Encoded` observation
  projector hooks and the observing transport move with Phase 6 because they
  need the observe adapter's `ObservationSink`.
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
  MiMo and Together now drive it in both modes. **Only Copilot's Chat half and
  Hugging Face remain** (see Next up #1), and after them the streamed
  malformed-input driver (Next up #2) is what closes the phase.

### Next up (ordered candidates)

1. **Phase 7 — the remaining provider models on the wire.**
   OpenAI Chat, Groq, Perplexity, Hyperbolic, Doubleword, Azure, Moonshot,
   MiniMax, Z.AI, Xiaomi MiMo and Together now drive the wire in both modes;
   this item's last two leaves are **Copilot** and **Hugging Face**.

   **Start with Copilot — its Chat half only.** Everything below was verified
   against `src/crig/providers/copilot.cr` and `vendor/rig/crates/rig-core/src/
   providers/copilot/`, so nothing has to be re-derived:

   - *What already exists*: `CompletionModel#completion`/`#stream` dispatch on
     `codex_model?` (`CODEX_MODELS` = `GPT_5_3_CODEX`, `GPT_5_1_CODEX`) — the
     codex models take the **Responses** path (`completion_responses`/
     `stream_responses`), everything else takes
     `completion_chat` (`copilot.cr:282`) / `stream_chat` (`:332`, with the
     hand-rolled `parse_chat_stream` at `:409`). The editor-identity headers are
     ported (`Copilot.default_headers(access_token, initiator, has_vision,
     intent)`, which also mints `x-request-id`), as are
     `Copilot.request_initiator`/`#request_has_vision`, the OAuth token
     exchange (`copilot/oauth.cr`), the token-derived base URL
     (`Client.base_url_from_token`) and the model lister.
   - *What upstream says*: `providers::copilot::wire::DIALECT` is
     `Dialect::gateway("copilot", "https://api.githubcopilot.com", …)` with
     `request_id_header: Some("x-request-id")`; its chat quirks are **baseline**
     (the differences — `hooks`, `verify_path: ""`, the embedding and Responses
     quirks — are not chat rules). So use **`Quirks.compatible`; do not add a
     `Quirks.copilot`**. The base URL is the bare host and the chat path is
     `/chat/completions` (no `/v1`); `FakeOpenAIChatServer` already answers that
     path.
   - *Write first*: `spec/crig/providers/copilot_wire_model_spec.cr`, in the
     shape of `spec/crig/providers/together_wire_model_spec.cr`: a
     `FakeOpenAIChatServer` bound to `127.0.0.1:0`, client pointed at
     `http://127.0.0.1:#{port}` (bare host, so the target is
     `/chat/completions`). Cells: a Chat-routed model posts `/chat/completions`
     with the shared body (a specific tool choice spelled as one function
     object, no `stream` key unary, legacy `max_tokens`); the recorded request
     carries `Authorization: Bearer …`, `editor-version`,
     `editor-plugin-version`, `copilot-integration-id`, `openai-intent`,
     `x-github-api-version`, `x-initiator` and a per-request `x-request-id`
     (assert the ones the client builds, not all); `X-Initiator` is `agent` once
     the history holds an assistant turn; the provider is `"copilot"` and
     `raw_response` is the whole body; a refused reply keeps the transport's
     status/headers **and** the reply's `x-request-id`; a stream carries the
     folded terminal record and the chunk id. A codex model must still take
     `/responses` (characterization only: the existing Responses cells cover
     it, so assert the route is unchanged rather than re-porting them).
     Expect the *stream* cell to be the one that goes red — the legacy chat path
     already builds the identity headers and the unary body, but its
     `parse_chat_stream` produces no terminal record. The wire's `ChatFrame`
     also models every field as optional (`id`, `model`, `choices`, `usage`,
     rest under `additional_params`), so Copilot's relaxed replies — a body
     without `object`/`created`, a choice without `index`/`finish_reason` —
     decode with no extra quirk, and the tolerance pinned by
     `spec/crig/providers/copilot_response_spec.cr` keeps holding.
   - *Then*: rewrite `completion_chat`/`stream_chat` onto
     `ChatWire.new(provider: "copilot", model: @model, base_url:
     @client.base_url, quirks: Quirks.compatible, headers:
     Copilot.default_headers(@client.access_token, Copilot.request_initiator(request),
     Copilot.request_has_vision(request), @intent), request_id_header:
     "x-request-id")` + `Driver::Model` +
     `HttpTransport(Native.new(HttpClient.origin(@client.base_url)))`, with
     `Completion::WireResponseMetadata` for the span and `WireChoices` for the
     stream; delete `parse_chat_stream` and the now-unused chat payload builder.
     **Keep** the `codex_model?` dispatch, the Responses path, the OAuth
     exchange, `with_intent`/`with_panel_intent`/`with_edits_intent`, the model
     lister and the embedding model.
   - *Watch out*: (a) `x-request-id` is minted per request inside
     `default_headers`, so build the headers per call, not once in the
     constructor; (b) a refusal must keep the **reply's** `x-request-id` — that
     is what `request_id_header:` is for; (c) upstream's dialect also reads
     `COPILOT_BASE_URL` as an alias of `GITHUB_COPILOT_API_BASE`
     (`base_url_env_alias`), but `Client.from_env` only reads the latter — add
     the alias in this feature; (d) do not model `model_route`/`hooks` on the
     wire — the provider already decides the route before a wire is built;
     (e) the inventory has no `copilot/wire.rs` rows yet, so add
     `src/providers/copilot/wire.rs::const::DIALECT` (chat half complete) plus
     the model's `CompletionModel.completion`/`.stream`/`type` rows.

   *Then*: **Hugging Face** — the one remaining provider, and the only one where
   two parallel vocabularies have to be reconciled: the port's
   `HuggingFace::SubProvider`/`SubProviderKind` (`client.cr`: `HFInference`,
   `Together`, `SambaNova`, `Fireworks`, `Hyperbolic`, `Nebius`, `Novita`,
   `Custom`, with `model_identifier` prefixing Fireworks ids and
   `completion_endpoint` returning `v1/chat/completions`) is a legacy twin of
   the wire's `OpenAI::Wire::SubRoute`/`SubRoute::Kind`
   (`src/crig/providers/openai/wire/sub_route.cr`: same members plus
   `FIREWORKS_PREFIX`, `slug`, `serves_model_routed_endpoints?`). Its model
   still hand-posts and parses through `HuggingfaceCompletionRequest` and
   `process_compatible_sse_stream` (`completion.cr:685`/`:708`), qualified by
   `@client.subprovider.model_identifier(request_model)`. The wire already
   carries both of its rules (`Quirks.huggingface`: no `response_format`, path
   `/v1/chat/completions`, `BodyRewrite::HuggingFaceRouter` qualifying the model
   through `sub_route`), so no new wire capability is needed: map the client's
   `SubProvider` onto a `SubRoute` (the same members; the durable fix is to have
   the client hold a `SubRoute` and keep `SubProvider` as a deprecated alias)
   and pass it as `sub_route:` — the rewrite then qualifies Fireworks models
   itself, so the provider must stop pre-qualifying the model. Keep the
   transcription/image-generation endpoints (`model_is_modality_path`), which
   stay outside the chat wire.

   The shape of every one of these is the same:
   `ChatWire` with the dialect's `Quirks`, `Driver::Model`,
   `HttpTransport(Native.new(HttpClient.origin(base_url)))`,
   `Completion::WireResponseMetadata` for the span, and `WireChoices` for
   streaming (dropping the provider's own streaming envelope and SSE parser).
   Check `Quirks` before writing code: every rule this group duplicates by hand
   so far already lives on the wire (Moonshot's steering/refusal, Hugging Face's
   `SubRoute`, DeepSeek's flattening, MiniMax's object-shaped tool arguments).
   A dialect with no quirks at all (MiniMax, Z.AI, Xiaomi MiMo) is
   `Quirks.compatible` — no constructor needed, and the same dialect serves
   several base URLs (Z.AI general/coding, Copilot's fronts), so keep the base
   URL the client's. A dialect with a path that carries its own `/v1`
   (Together, Hugging Face) takes it as `completion_path`, with the bare host as
   the base URL.
   The one dialect that needed new wire capability was Azure (deployment routing
   → `Chat::Routing` + `ChatWire#api_version`), which is a five-line change when
   it happens.
   After the providers, item 2 below (the streamed malformed-input driver) is
   what closes Phase 7.

   **Provider-switch procedure** (the ten provider switches landed so far —
   Groq, Perplexity, Hyperbolic, Doubleword, Azure, Moonshot, MiniMax, Z.AI,
   Xiaomi MiMo, Together — all followed it; copy it and nothing else has to be
   re-derived):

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

2. **Phase 7 — the streamed engine consumes the typed malformed-input error.**
   The assembler seam and the run's recovery are ported; the driver is what
   remains: feed `Operation::MalformedToolInput`/`Wire` stream errors into
   `StreamedTurnAssembler#surface_malformed_input`, call
   `AgentRun#resolve_streamed_invalid_tool_call`, apply the
   `StreamedResolution` back to the assembler, and route `Ignored` (needs an
   empty assembled turn). Today `AgentRunner` drives unary completions, so the
   runner-level end-to-end cells of `malformed_tool_args_tests.rs` cannot be
   ported yet. It is an epic: split it into the turn driver, the hook dispatch,
   and the abandoned-turn drain.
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
5. **Phase 5 — remaining provenance work.** The signature-slot round-trip
   specs behind upstream `Sealed<Reasoning>` (the model label is ported).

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
ameba src spec                         # 275 files, 0 failures (~10 min first compile)
crystal spec                           # 2695 examples, 0 failures, 0 errors
```

Last green at the Together-on-the-wire commit (`eeaac8e`).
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
| 2 | Wire model and transport ownership | in progress — framing, the frame classifier, `Secret`, `Encoded`/`Body`, the model-listing corpus, the `wire.rs` data-model vocabulary, the synchronous reply-decode core, the `Wire` contract plus the frame-fed `Driver`, the transport reply vocabulary (`Exchange`/`Opened`/`Opening`/`Transport`), `Driver::Model` (`call` + `stream` with `Streaming::Streamed`), request validation (`Operation#validate`/`Wire::RequestError`), the completion operation (`Completion`/`Finish`/`Turn` + `Streamed#partial`/`message_id`/`reasoning_issuer`), and the buffered pending-call writer (`CallFragment`/`Pending`/`call_fragment`/`announce_pending`/`decorate_pending(_at)`/`pending_*`/`close_pending`/`drop_pending`/`DuplicateCallId`), the relayed completion stream (`Relayed`/`Streamed#into_relay`/`RelayedStream.relay`), and the OpenAI Chat stream decoder (`Thoughts` + `OpenAI::Wire::Chat`), the HTTP transport (`Driver::HttpTransport` over any `HttpClientExt`), and the bundled client (`HttpClient::Native` over Crystal's `HTTP::Client`, with `ChatWire` + `Driver::Model` proven end to end over a real socket) are done; the `Encoded` observation projector hooks and the observing transport are Phase 6, other provider decoders and the Chat unary/`raw`/encode work are pending, and the unary failure enrichment is pending |
| 3 | Client collapse to `Provider` + `Has*` | not started |
| 4 | Operations and unified errors | in progress — `ToolOutput`/`ToolExecutionError` debug redaction done; the unified operation error, request-error classification, modality builders, credential redaction, and error-taxonomy specs are pending |
| 5 | Transcripts, ids, reasoning provenance | in progress — counter/newtype ids, the transcript validator, the reasoning-provenance primitives (`Issuer`, `SealedReasoning`, `Reasoning#sealed`, the OpenAI-family issuer helpers), the sealed-reasoning message wiring plus `replayable_to`/`replays_to`, and the Anthropic, Gemini, Ollama, Cohere, OpenAI Chat, OpenRouter, and relay-front encoders (decode attribution and request-side replay) are done; the model label (`ModelRef`) is done and the signature-slot round-trip specs are pending |
| 6 | Observe scrub and telemetry spans | in progress — scrub helpers and `SseTail` are done; GenAI spans and telemetry tests are pending |
| 7 | OpenAI-family wire parity | in progress — model constants, llamacpp, Responses strict tools/citations/phase/compaction, the Responses input reasoning item's text content/signature, lenient Responses metadata decode, in-band compatible-SSE error detection, Copilot editor-identity/vision headers, the request-local tool-id spelling (`WireIds`), a large batch of OpenAI Chat unary cells, the unary `chat.completion` body with bare-string gateways through the same decoder, the streamed terminal `raw` record (provider usage verbatim, `logprobs`, accumulated envelope fields, and the dialect's reasoning-count trust), the Chat wire's request `encode` (`ChatWire`, mode-driven stream flags, output-cap spelling, reasoning scoping, file-id refusal) with the `additional_params.tools` split, Groq's dialect rewrite, Mistral's body rewrite, DeepSeek's body rewrite, OpenRouter's body rewrite, the plain-text Mira/Perplexity/Hyperbolic branches, the llama.cpp/Moonshot/Hugging Face typed rewrites (refusal, steering, `SubRoute` model qualification) plus the forced-function `ToolChoice`, and the sans-IO streamed invalid-tool recovery (typed malformed reason + fail/retry/repair/skip with partial-turn rollback) are done, and the Chat client's switch onto the wire has landed provider by provider (OpenAI Chat, Groq, Perplexity, Hyperbolic, Doubleword, Azure, Moonshot, MiniMax, Z.AI, Xiaomi MiMo, Together); the remaining OpenAI-compatible models (Copilot, Hugging Face), the streamed driver that feeds the provider's typed error into the invalid-tool recovery (and `StreamedResolution::Ignored`), plus the remaining provider diffs/cassette specs, are pending |
| 8 | Gemini caching and usage mapping | in progress — cached-content request types/client/status triage, listing ceiling, and the usage mappings are done; automatic caching enablement and fixture specs are pending |
| 9 | Anthropic, Cohere, remaining providers | in progress — model families, mid-conversation placement, and rejection-of-forced-tool-choice are done; streaming/tool/citation/cache semantics, the Cohere/VoyageAI/Doubleword/HuggingFace/Mistral/Venice deltas, `typesafeai`, and removals are pending |
| 10 | Vector stores, embeddings, loaders | in progress — distance determinism, in-memory-store fixes, image helpers, and the EPUB strip-XML port are done; WASM bounds, the builder/request/LSH diffs, embedding/loader changes, and the new store tests are pending |
| 11 | Media modalities | in progress — the audio/image/transcription builder fixes are done; provider-response normalization and the remaining builder specs are pending |
| 12 | Non-core crate splits and ECS scope | in progress — the `rig-cassette` decision is recorded; the remaining packaging decisions are pending |
| 13 | Corpus, inventory, release gate | not started |

## Session continuity

`plans/parity.md` (this file) is the single source of truth for where we are;
do not re-derive state from git history. At the start of every session:

1. Read the [Where we are](#where-we-are) block above: [Plan files](#plan-files-status-and-what-is-being-worked-on)
   (which plan is live), **Last landed**, **Next up**, and the **Crystal porting
   gotchas**. The next feature is the one **Next up #1** names — open
   [plans/v43.md](./v43.md) for *that* item: its first unchecked leaf is not
   necessarily next (the provider-model work lands item by item, while the
   malformed-input driver is Next up #2). The
   generated inventory's `missing` rows lag the code — verify a candidate
   against `spec/` before trusting it.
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

