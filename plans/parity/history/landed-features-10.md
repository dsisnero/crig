# Landed feature history — part 10

**Status: archived snapshot (2026-11-28).** Historical figures and next steps
are preserved as recorded; resume only from [the live roadmap](../../parity.md).

- Phase 13 — the shared wire model, verified whole. All 45 rows of `wire.rs` and
  `wire/secret.rs` map, so this is the second family to close with **no gap**:
  `Body` (bytes or multipart, rendering its shape and size but never its bytes),
  `Encoded` with every setter a wire states (`request_id_header`,
  `relaxed_content_type`, `route`, `projection`, `analysis_only`), `Descriptor`
  with its capabilities and telemetry mapping, `Capabilities`, `Flow`/`Mode`,
  `Out`, `Reply`, `Shared`, `Decoder`, `Fold`, `Operation`, `Wire`, `Json`,
  `Call#instrument`, the `WireEvent` factories, and `Secret` with its whole
  contract (redacted rendering, sentinel-to-empty deserialization, `expose`,
  `empty?`) — already pinned by `spec/crig/wire/encoded_spec.cr` and
  `spec/crig/wire/secret_spec.cr`. Four rows are documented `partial`s for one
  reason worth naming: `Free`, `Assembled`, `Ended` and the sealed
  `Closing`/`Emit` traits are Rust **type-system devices** — markers and
  zero-sized proofs that make a fold's contract unforgeable at compile time.
  Crystal's folds are structural, so nothing is modeled and nothing observable
  changes. The triage ratchet moves to 314. Next: the small provider families,
  the last groups that can still hide a real gap.

- Phase 13 — the observation vocabulary, and the adapter half behind it. The
  group splits three ways and each part landed as what it is. The **adapter
  half** maps onto the port's value model (`AdapterEvent`, `AdapterUsage`,
  `AdapterVerdict`, `AdapterErrorBoundary`, `ObservedError`, `ObservationSink`,
  the scrubbing helpers), and its three cells hold: two failures at different
  boundaries stay distinct, a credential split by a control character cannot be
  reconstituted, and a URL's userinfo and credential query parameters are
  scrubbed out of a message or an allowlisted header echo. The **vocabulary**
  landed as data a trace carries: `Stage` (the seven places a fact can be seen,
  snake-case both ways), `Emitter` (name and optional version, with `unknown`
  reserved rather than inferred) and `Reason` (a code a comparison keys on and
  a detail a reader reads, with `from_report` taking a report's kind and
  message). Coverage: `spec/crig/observe/vocabulary_spec.cr` (5 cells, red
  first). The **observation log** — `Observation`/`Action`/`Subject`/
  `OutcomeSummary`, the capture-and-ring `ObservationLog`, `ObservationTrace`,
  the `Clock`/`Witness`/`HostAction` traits and the live attempt context — is
  registered in Phase 12, because an observation states which effect it is
  about and that needs the bus's ids. The triage ratchet moves to 359. Next:
  `wire`.

- Phase 13 — the serve group, and the one piece of it that is data. The erased
  handler is Phase 12's runtime, but `ServingPolicy` is not: it is the driver's
  command and event capacities and its per-handler ordering flag, retained so a
  recording and its replay agree about how many commands and events a run held.
  It landed as `src/crig/serve/serving_policy.cr` with upstream's defaults (16
  commands, 64 events, concurrent serving) and its stored form, covered by
  `spec/crig/serve/serving_policy_spec.cr` (2 cells, red first). The other 75
  rows are registered in Phase 12 with the reason each waits: the reply/stream
  union, the dispatch identity, the resolver and tap, the four adapters, the
  recorder, the writer, and the layer vocabulary — whose payloads
  (`Decision::Patch(EffectKind)`, `Verdict::Replace(Outcome)`) need the effect
  half that list already holds, so it lands after that, not before. The triage
  ratchet moves to 438. Next: `observe`.

- Phase 13 — the effect key grammar, and the half of `effect/` that is
  vocabulary. The group was expected to register whole, but a handler key is
  data, not dispatch: `src/crig/effect/` now holds `HandlerKey` (a transparent
  string) and `KeyParts` (its grammar, `owner/kind:label#generation`) plus the
  six family key constructors. The grammar's defining property is that every key
  reads back into its parts and writes out unchanged — the owner takes the first
  `/` only when both sides are non-empty, the generation takes canonical decimal
  digits after the last `#` (a lone `0` counts; `00`, `+1`, `-1` and an
  overflowing decimal stay label text), and the kind takes the first `:` the same
  way — so a recorded or stored key is safe to replay. Coverage:
  `spec/crig/effect/key_grammar_spec.cr` (4 cells, red first). The other 54 rows
  are the bus the keys select into: dispatch, the served-effect traits, the
  family DTOs, the descriptors and the row algebra, all registered in Phase 12
  with the row algebra named as the next buildable piece. The triage ratchet
  moves to 514. Next: `serve`.

- Phase 13 — the error taxonomy, verified whole. All 53 rows (`error.rs` and its
  tests) map onto landed counterparts, so this slice is the first to close with
  **no gap at all**: `ErrorKind#code` (and `from_code`, which refuses an unknown
  code rather than filing it as `Other`), every `ProviderError` constructor with
  its `kind`/`retryable?`/`report`, the nine `with_*` setters spread over the
  error and the report, `ErrorReport.new` and its `provider_response_body`
  through the shared helper module, `EncodeError.request`, `MemoryError#report`
  and `ToolExecutionError#report`, plus the report's stored form, the retry
  table, the decode boundary, and the vector-store and memory wrappings that
  keep their nested sources. Two cells make the tool half explicit
  (`spec/crig/tool/retryability_spec.cr`): the override-then-default verdict
  with a refusal's disposition, and one answer through the stored value, the
  predicate and the report for every kind. The two Rust type aliases
  (`BoxError`, `SharedError`) stay `partial` — Crystal has no boxed error, so a
  cause travels as an `Exception?` field. The triage ratchet moves to 587. Next:
  the `effect`/`serve` registrations, which will not map.

- Phase 13 — the provider registry, and the feature behind the registration.
  `providers/registry.rs` (57 rows) looked like another pass of "unported by
  design", but its credential-free half is a real host-facing catalog and was
  buildable now, so it landed instead of being registered: `Format`,
  `SelectionError`, `ProviderId`, `ProviderConfig`, `Provider`, `RefError` and
  `ProviderRef` in `src/crig/providers/registry/`, over the three dialect tables
  (`OpenAI::Wire::Dialects`, `Anthropic::Wire::Dialects`, Gemini's own name,
  plus a new `Gemini::API_KEY_ENV`). A reference reads
  `vendor[/format]:model`, canonicalizes a bare vendor to its qualified spelling
  (`deepseek:chat` → `deepseek/openai:chat`), keeps the model identifier's own
  `:` and `/`, and never carries a credential: it stores as that string when it
  names a registered selection, or as `{config, model}` when it carries an
  explicit configuration whose host and options must survive. Resolution refuses
  an ambiguous bare vendor with the qualified alternatives it accepts, an
  unknown family name, an unregistered pair, and a malformed selection, each by
  kind. Coverage: `spec/crig/providers/registry_spec.cr` (19 cells, red first).
  The half that cannot be built yet is the live one — turning a reference into a
  running model needs the erased-model construct and the serve handler — so
  `completion_model`/`completion_model_with`/`completion_handler` and the five
  endpoint cells are registered in Phase 12's deferred list with their
  stand-ins. The triage ratchet moves to 640. Next: the rest of the
  registration passes.

- Phase 13 — OpenAI's `wire*` family, and the route-dispatching wire it is
  missing. 61 of the 88 rows are mappings and now name their homes: the
  `OpenAIConfig` surface (its constructors, the env readers, every `with_*`
  setter, the route and instruction placement), the dialect table's regional
  rows and its `all`/`by_name` registry, the chat wire's three opt-ins and its
  five cells, the terminal-record DTO and its usage normalization (with the
  dialect's unreliable-reasoning quirk), the non-chat wires and the rerank
  shape. Two cells are new: the rerank wire's Jina body and its batching ceiling
  (`wire/rerank_wire_spec.cr`), and the Responses strict-tools default as the
  dialect's own capability rather than the chat route's. The other 26 rows are a
  **genuine gap, registered in Phase 9**: upstream has one wire over the
  chat/Responses choice — `wire::route::OpenAiWire` with `OpenAiEvent`/
  `OpenAiDecoder` — that picks its route from the configuration, the dialect's
  `model_route` hook and the model name, and whose option setters no-op on the
  route they do not belong to; the port returns the union
  `ChatWire | Responses` and each wire carries its own options, so every
  per-route behavior is reachable but no object states which options apply
  where. The hooks (`DialectHooks`, `CompletionEnvelope`, `ModalityEnvelope`)
  are registered with it: the port keeps Copilot's envelope in its client and
  its route rule in `codex_model?`. Why the port cannot simply wrap: its writer
  is typed by the event (`Wire::Out(Op, E, …)`), so a union decoder needs an
  adapter that narrows to each sub-decoder's writer. The triage ratchet moves to
  697. Next: the registration passes, which are the largest drain left.

- Phase 13 — OpenAI's Responses family, and the four gaps it hid. Most of the 52
  rows mapped onto the existing Responses specs (phase replay and slots,
  metadata, terminal statuses, strict tools, websockets, compaction). Four
  behaviors were not: **request-local tool ids** were never planned on this
  wire, so a rig-issued call went out under a random core id while the Chat wire
  spelled `tool-<n>` — `ResponsesRequestBuilder#build` now runs `WireIds` over
  the source history and `InputItem.assign_wire_tool_ids`/`#with_call_id` assign
  the spelling in source order; **the reply's message id** preferred the
  terminal body's first message item where upstream's recorded
  `output_item.done` id outranks it, so a gateway that renamed items mid-stream
  reported the wrong `msg_…`; **an unparseable function-call restatement became
  a tool call** (upstream closes it with `IfMalformed::Drop`); and a
  **websocket close frame** flattened to a fixed sentence instead of the peer's
  own reason. The pass also made the *unary* Responses fold parse a call's
  arguments where it had passed the wire string through — the fold-parity cell
  caught the streamed/unary disagreement. Coverage:
  `responses_api/streaming_classification_spec.cr` (4),
  `responses_api/streaming_restatement_spec.cr` (11),
  `responses_tool_ids_spec.cr` (2), a websocket close-reason cell and the
  explicitly strict wire tool beside a caller's non-strict one. Two cells stay
  on the wire because the legacy `ResponsesCompletionModel` fold attributes text
  by item id rather than by output slot; that divergence is registered in Phase
  9's deferred list with its stand-in and the specs to keep green. The triage
  ratchet moves to 785. Next: the OpenAI `wire*` family.

- Phase 13 — OpenAI's chat-completions family, and the three gaps it hid.
  Most rows mapped (the image tool-result gate, refusals, `service_tier`,
  `tool_choice`, the file-id document part, mixed user content, tool-call
  truncation, reasoning keys), and two coverage cells were missing — a mixed
  text-and-image result refused as a whole, and an image part round-tripping
  through its wire tag. Three behaviors were not ported. **Video parts** had no
  spelling on this wire: a `UserContent::Video` was refused as unsupported, so
  `Chat::UserContent` gained the `video_url` part both ways (a URL as it is,
  base64 bytes as a data URI in their own mime type, the sources a string
  cannot carry refused) and OpenRouter's own part maps it. **Request-local tool
  ids** were never planned: `WireIds` (landed for Gemini's Interactions route)
  now runs over the Chat request, so a rig-issued id replays as a deterministic
  `tool-<n>` no provider id of the request uses and each result answers its own
  call. **Structured reasoning replay** was decode-only — the
  `reasoning_details` quirk was read by the fold and never written, so a signed
  OpenRouter turn replayed as plain text. `Wire::Chat::ReasoningDetail` now
  carries id, format and index both ways and `from_content` builds the entries
  from core reasoning parts. Coverage: `chat_video_part_spec.cr` (4),
  `wire/chat_tool_ids_spec.cr` (the upstream transcript),
  `wire/chat_reasoning_detail_replay_spec.cr` (2), two gate cells and a
  refusal-join cell, and an `additional_params`-precedence cell on the wire. The
  OpenRouter rewrite cell was corrected with it: it had asserted the
  `reasoning_content`→`reasoning` rename on a turn the shared message no longer
  writes that key for. The triage ratchet moves to 837. Next: the OpenAI
  responses_api family.
