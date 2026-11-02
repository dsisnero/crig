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
| [`plans/v43.md`](./v43.md) | v0.43.0 checklist, per item | **in progress — work here next**: the **Responses wire** (`responses_api/wire.rs`), slice 3 = the `OpenAiWire` dialect configuration — see [Pick up here](#pick-up-here-next-session). Slices 1 (the descriptor and encoder) and 2 (the decoder and fold, plus the ChatGPT provider on the wire) are landed; the Copilot/OpenRouter non-chat routes wait on the non-completion operations |
| [`plans/parity/v43-active.md`](./parity/v43-active.md) | v0.43.0 phase status roll-up + exit conditions | **in progress** (the same phase as above) |
| [`plans/parity/v42-historical.md`](./parity/v42-historical.md) | v0.42.0 plan, all phases | complete — closed, do not restart |
| [`plans/parity/v41-and-earlier.md`](./parity/v41-and-earlier.md) | v0.41.0 – v0.39.0 plans | complete — closed |
| [`plans/v43_phase_0_triage.md`](./v43_phase_0_triage.md) | v0.43.0 delta triage detail (Phase 0) | complete |

Only one phase is live at a time. Resume from **Next up** here, take the item in
`plans/v43.md`, and refresh this file's **Where we are** block plus the
`plans/parity/v43-active.md` phase row when the item or phase lands.

### Pick up here (next session)

**Current focus:** Phase 7 — the Responses wire. The wire is now complete on both
sides: `Responses` describes and encodes its request, and `Responses#decoder`
returns the ported `ResponsesDecoder`, which folds the SSE stream, a unary body
and a replayed body into the same `Crig::Streaming::StreamEvent` vocabulary the
Chat wire uses. The ChatGPT provider already drives `Responses` + `Driver::Model`
+ `HttpTransport` in both modes, so the codex gateway's request rules and reply
folding are exercised end to end. What remains of the wire is its dialect
configuration, and then the non-chat routes.

1. **Slice 3 — `OpenAiWire` configuration** (next). Upstream's dialect table
   (`providers/openai/wire/tests.rs`): a serialized config that carries no key
   material, dialect round-trips by name, the per-dialect credential header, and
   the listing and verify URLs for all thirteen dialects. Deferred so far
   because it restructures every OpenAI-family client — the port keeps that data
   in each client plus `Chat::Quirks`, and each provider builds its own
   `ChatWire`/`Responses`. Treat it as its own item: upstream's `OpenAIConfig`
   plus the `Dialect` table (name, base URL, credential header, `Quirks`, the
   route set) as a config a provider client can produce, with upstream's cells
   ported first.
2. **Phase 7 — the Copilot/OpenRouter non-chat routes.** The embeddings and
   model-listing routes those provider clients still own instead of the wire.
   Both wait on the non-completion operations (`Crig::Operation::Embedding`,
   `Crig::Operation::ModelListing`), which the port has not ported, so this is a
   Phase 2 slice first: port the operation vocabulary, then move the routes onto
   it.

**Known gaps found while landing the recent work** (each small, each with an
upstream cell, none blocking slice 3):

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

### Last landed (newest first; full history in `git log --oneline`)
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
  descriptor, its encoder and its decoder (slices 1 and 2), with the ChatGPT
  provider driving it in both modes. What is left of Phase 7 is the
  `OpenAiWire` dialect configuration plus the non-chat routes (see
  [Pick up here](#pick-up-here-next-session)).

### Next up (ordered candidates)

1. **Phase 7 — the Responses wire.** Only the `OpenAiWire` dialect
   configuration (slice 3) is left, with the cells and the shape to start from
   in [Pick up here](#pick-up-here-next-session) above. Slices 1 (descriptor and
   encoder) and 2 (decoder and fold, plus the ChatGPT provider on the wire)
   landed.
2. **Phase 7 — the Copilot/OpenRouter non-chat routes.** The embeddings and
   model-listing routes those provider clients still own instead of the wire.
   Both wait on the non-completion operations
   (`Crig::Operation::Embedding`, `Crig::Operation::ModelListing`), which the
   port has not ported, so this is a Phase 2 slice first: port the operation
   vocabulary, then move the routes onto it.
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
6. **The two known gaps** recorded under [Pick up here](#pick-up-here-next-session)
   (the flushed-call-before-error interrupt, and `SummaryPartChunkPart`'s
   missing content-part treatment) — small, independent, each with its cell.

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
ameba src spec                         # 282 files, 0 failures (~10 min first compile)
crystal spec                           # 2776 examples, 0 failures, 0 errors
```

Last green at the Responses-wire decoder commit (slice 2).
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
| 7 | OpenAI-family wire parity | in progress — the provider-model half, the run surface, the Responses decoding and the Responses wire's descriptor/encoder are complete (every OpenAI-compatible provider model rides `ChatWire`; the buffered and streamed drivers agree on what the hooks see; the Responses decoders fold alike, repair codex envelopes, capture the terminal record as `raw`, skip unmodeled parts and invented frames, fail on corrupt or provider-failed frames, and keep a reasoning item's visible text and signature; the ChatGPT dialect applies its request rules through the Responses wire and folds the codex stream through its decoder; the Responses wire is complete on both sides — descriptor, encoder and decoder). What remains is the `OpenAiWire` dialect configuration (slice 3, see **Pick up here**) and the Copilot/OpenRouter non-chat routes, which wait on the non-completion operations |
| 8 | Gemini caching and usage mapping | in progress — cached-content request types/client/status triage, listing ceiling, and the usage mappings are done; automatic caching enablement and fixture specs are pending |
| 9 | Anthropic, Cohere, remaining providers | in progress — model families, mid-conversation placement, and rejection-of-forced-tool-choice are done; streaming/tool/citation/cache semantics, the Cohere/VoyageAI/Doubleword/HuggingFace/Mistral/Venice deltas, `typesafeai`, and removals are pending |
| 10 | Vector stores, embeddings, loaders | in progress — distance determinism, in-memory-store fixes, image helpers, and the EPUB strip-XML port are done; WASM bounds, the builder/request/LSH diffs, embedding/loader changes, and the new store tests are pending |
| 11 | Media modalities | in progress — the audio/image/transcription builder fixes are done; provider-response normalization and the remaining builder specs are pending |
| 12 | Non-core crate splits and ECS scope | in progress — the `rig-cassette` decision is recorded; the remaining packaging decisions are pending |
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

