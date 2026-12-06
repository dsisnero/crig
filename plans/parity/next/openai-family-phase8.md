# Phase 8 record: the OpenAI family

**Status: complete (2026-12-05). 8A–8N are landed, and the one registration
this phase handed on — the typed provider-option/streaming cells — closed in
Phase 9's features 9D/9E.**
Pin: rig-core v0.44.0
(`2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`).

## Resume

Read `../../parity.md` **Where we are** / **Pick up here**, run the four gates with
`CRYSTAL_CACHE_DIR` off the repo volume, then start **the agent's
`Item(StreamEvent)` adoption** (its scope and the specs to keep green are in the
8F section below), then the ten remaining dialect tables. Never stage the
unrelated `.env.enc.json` or `shard.lock` changes. The family's checklist and
deferrals live in `../../v44.md` Phase 8.

## 8A — surface reconciliation (complete)

Twenty declaration rows in `providers/openai/wire/{auth,modality,route}.rs` that were still
`missing` all had their behavior in the port: `Auth`/`AuthAlternative`/`Identity`/
`CallerIdentity`/`with_auth`/`with_alternate_key`/`with_account_id`
(`wire/auth.cr`, `wire/caller_identity.cr`, `config.cr`), the image/speech/transcription
bodies, embedding width types/quirks, `serves_model_routed_endpoints`,
`with_audio_api_version` (`wire/*_body.cr`, `wire/embedding_quirks.cr`, `wire/sub_route.cr`,
`config.cr`), and `Route::OpenAiReassembler` (`wire/route/open_ai_wire.cr`). The rows now
carry their files and cells. The `[DONE]`-without-`finish_reason` quirk is
`Chat::Quirks#done_without_finish_reason?`. Correction: the pinned gateway user agent
still carries the crate version, and the port matches it — the plan's #2751 note was
stale, so no behavior changed.

## 8B — shared Chat merge and finish vocabulary (complete)

- The ten `providers/openai/wire/dto/tests.rs` rules pass against
  `Chat::Fragments.merge` (`spec/crig/providers/openai/wire/dto_merge_spec.cr`).
- The finish vocabulary moved into
  `src/crig/providers/internal/openai_chat_completions_compatible.cr`
  (`CHAT_FINISHES`/`NATIVE_FINISHES`, `finish_reason`/`native_finish_reason`), and the
  Chat stream decoder calls it; both vocabulary cells pass.
- Correction: the pinned `chat/document.rs` keeps `merge_delta`/`merge_call`/
  `merge_appending` for calls, logprobs and audio, so the port's are not stand-ins.

## 8C — the typed Chat request carrier retired (complete)

- `ChatWire#encode` builds its body through
  `src/crig/providers/openai/wire/chat/body.cr::Body.build` (the pinned `chat.rs::base`):
  typed tools + passthrough merge, `tool_choice`, the deferred `response_format`, the
  payload, the additional-params merge and the modern cap rename, against the history
  encoder, honouring `request.model` and the Hugging Face qualification.
- Deleted: `OpenAIRequestParams`, `Chat::CompletionRequest`
  (`from_converted_history`/`merge_function_tools`/`function_tool`/
  `response_format_params`/`to_body`), `refuse_tools_on_reasoning_chat!` and its GPT-6
  tables, and the dead `prepare` helper (its `GroqCompoundTools` fold was already a no-op;
  that legacy tag stays Phase 11 debt).
- Cells: `gpt6_chat_tools_spec.cr` asserts the vendor API (every GPT-6 model advertises the
  caller's tools on the native wire); `chat_request_parts_spec.cr` signs off
  `user_parts_take_their_wire_shapes`; `mixed_user_content_spec.cr` has the string-form
  result cell; the five `wire/chat/request_tests.rs` rows are `ported`.

## 8D — the Chat wire corpus (complete)

Both pinned test files are ported on the native path, in
`spec/crig/providers/openai/wire/{chat_reported,chat_wire_corpus}_spec.cr`.

**A. `providers/openai/wire/chat/reported/tests.rs` — 12 cells.** The recorded
cells read the pin's corpus in place through `Crig::Cassette` (Perplexity,
Venice, OpenRouter); the shapes no recording carries are hand-built frames. Every
cell that can be checked both ways folds the stream, refolds the unary document
it rebuilds, and asserts both give the same citations and cost. Cost coverage:
Perplexity's split `usage.cost`, Venice's top-level `cost.usd` (both shapes),
OpenRouter's `usage.cost` (both shapes), xAI's `cost_in_usd_ticks`, a gateway's
string `cost` chunk, and `Reported.cost`'s string/number/absent top-level reads.

**B. `providers/openai/wire/chat/tests.rs` — the 10 unported cells plus
`an_invented_call_field_replays_and_an_invented_message_field_does_not`.** The
`[DONE]` finish policy (five cells) builds its gateway with the pinned
`Chat::Quirks#done_without_finish_reason`, added here because the pinned cell
constructs the dialect that way. `a_gateway_may_answer_with_a_bare_string` was
already `ported` (`chat_unary_body_spec.cr`, `chat_mira_replay_spec.cr`), so it
is not restated. The rebuilt-document cell reads the recorded stream rather than
a hand-built one, and the replays of invented fields adapt the history without
tools, as the pinned cell does.

**Retirement: `refuse_file_ids`.** The pinned cell
`openrouter_gets_a_placeholder_for_a_file_id_document` proves v0.44 leaves an
unsendable document as the history placeholder
(`completion::history::DOCUMENT_UNSENDABLE`) instead of refusing the request.
`v44_delta_symbols.tsv` already records the symbol `removed`, so `ChatWire` no
longer raises `Crig::EncodeError`: the refusal and the `chat_encode_spec.cr`
cell that pinned it are deleted.

**Harness fix.** `extension_encoded_body` now encodes the value
`Operation::Completion#prepare` returns. `CompletionRequest` is a struct, so the
previous `prepare(request, wire)` call discarded the prepared copy and every
cell using the helper encoded an unprepared request. The OpenRouter file-id cell
is the one that noticed.

## 8E — Copilot configuration and wire storage (complete)

The pinned `providers/copilot/wire.rs` surface replaces the client/model stand-ins:

- `src/crig/providers/copilot/config.cr::CopilotConfig` is the storable
  configuration upstream describes: `api_key: Secret` plus `base_url`, with `new`,
  `from_auth(context)`, `from_env`, `with_base_url`, `completion`, `embedding`,
  `models`, `uri` and a stored form whose credential is the redacted sentinel.
- `src/crig/providers/copilot/wire.cr::CopilotWire` is the route's `OpenAiWire`
  plus the conversation intent, implementing the wire protocol itself: `encode`
  stamps the editor envelope after the shared authentication step (replacing the
  credential header, never appending a second), `describe`/`decoder`/`reassembler`
  delegate to the stored route wire, and the value round-trips through JSON with
  its intent (`panel`/`edits`, upstream's serde rename).
- `CompletionModel` now **holds** one `CopilotWire`; `Copilot::Client#completion_model`
  builds it once from `CopilotConfig#completion`, so a host's stored configuration
  is the one that sends instead of being rebuilt per call (the divergence this
  deferral existed to close).
- `OAuth::AuthContext` carries the `api_base` the exchange named, and
  `CopilotConfig.from_auth` prefers it; `Client#authenticate` keeps an explicitly
  named base, as upstream's `authenticate` does. `oauth_authenticate` keeps the
  prior name and stores the signed-in configuration.
- `OpenAiWire`/`ChatWire`/`Responses` gained `with_api_key`, the immutable
  equivalent of upstream's stored `provider.api_key` field: a wire reloads
  without its credential, so a host supplies it again.
- The cell `a_manual_copilot_wrapper_keeps_its_envelope_after_deserialization`
  passes in `spec/crig/providers/copilot/wire_spec.cr` (both routes, one
  `Authorization`, the edits intent), beside the `CopilotConfig` storage cell.
  The six provider specs stay green (`copilot_wire_model_spec.cr`,
  `responses_native_model_spec.cr`, `session_env_spec.cr`,
  `copilot_headers_spec.cr`, `copilot_credential_redaction_spec.cr`,
  `copilot/auth_spec.cr`).

## 8F — the legacy model stream API and the WebSocket parser (complete)

The deferral's two halves:

- **The public wrappers already returned the native core stream.** The OpenAI Chat and
  Responses models, ChatGPT's `ResponsesCompletionModel` and Copilot's `CompletionModel`
  each delegate `stream` to the wire's `Driver::Model#stream`: the `Streamed` whose items
  are the operation's events and whose `finish` is the folded response. The plan's note
  that they "still return the legacy choice adapter" was stale — nothing in `src/` builds
  one — so no wrapper changed. Correction recorded like 8A's user-agent note.
- **The typed WebSocket parser is retired.** `responses_api/streaming.cr` and its typed
  chunk vocabulary (`ResponseChunk`, `ItemChunk`, the part structs,
  `StreamingCompletionChunk`) are gone with `ResponsesFrames.parse_chunk`: the pin removed
  those symbols (v0.44 delta triage, `phase_08`). `parse_server_event` now delegates to the
  wire's one classifier (`ResponsesClassifier.classify` + `Driver.triage`), and
  `ResponsesWebSocketEvent` carries the pinned raw shape — `Response{kind, response}`,
  `Item(payload)`, `Error`, `Done`, `Unknown` for an unmodelled payload (the port used to
  skip one; the pin passes it through). `terminal?`/`response_id` read the kind alone, so a
  sparse terminal event still ends the turn, and the session's turn state reads the same raw
  fields.
- Cells: `a_terminal_without_its_response_object_still_ends_the_turn`
  (`websocket_spec.cr`) and `a_turn_records_the_response_its_events_rebuild`
  (`websocket_conformance_spec.cr`), beside the migrated websocket/script/conformance
  cells; the serde wall names the one parse left (the event envelope's `type`).
- **The agent's item adoption landed as 8N** (below): `StreamedTurnDriver` and
  `StreamedTurnAssembler` ingest core `Item(StreamEvent)`s, and
  `StreamAssistantItem`'s payload is that item. The legacy accumulator
  (`Crig::StreamingCompletionResponse`, `RawStreamingChoice`,
  `StreamedAssistantContent`) is gone from `src/`.

## 8G — the remaining typed Responses API (complete)

The deferral's stand-ins were already retired (Phase 6C), and the pinned
`responses_api/mod.rs::{input,base,responses_request}` are `ResponsesInput#items` and
`ResponsesBody#build`/`#base`; the model's `build_request` and the WebSocket turn build
through `responses_request`. Cells: `completion_captures_the_provider_body_as_raw`
(`spec/crig/providers/openai/wire/responses_raw_capture_spec.cr`) and
`each_dialect_encodes_what_its_endpoint_reads`
(`.../responses_media_matrix_spec.cr`). See `../../v44.md` **Feature 8G**.

## 8H — OpenAI's catalog body checks (complete)

`Merge::CatalogRefusal`/`Merge.catalog_refusals`
(`src/crig/completion/options/merge.cr`) is the shared policy, and
`OptionsCheck.check_body` (`src/crig/providers/openai/options_check.cr`) reads the
body's model entry: sampling off while it reasons, Chat-Completions tools off where
reasoning cannot be, naming the effort field a fix uses. Both encoders call it on the
final body. Twelve cells in `spec/crig/providers/openai/options_check_spec.cr`.
Divergence: the port's preparation folds typed layers into `additional_params`, so
"rig wrote it" is read by comparing against the typed sources. See `../../v44.md`
**Feature 8H**.

## 8I — the OpenAI dialect's option mapping (complete)

`src/crig/providers/openai/options.cr` answers every option for OpenAI's two
endpoints (catalog reads and the id-only fallbacks, `reasoning`, `cache`,
`service_tier`, `verbosity`, `parallel_tool_calls`, `top_p`, `seed`, `stop`), and
`OpenAiWire#map_options` now asks the route's wire. Cells: the OpenAI rows in
`spec/crig/completion/option_matrix_spec.cr` and
`spec/crig/providers/openai/options_mapping_spec.cr`. See `../../v44.md`
**Feature 8I**.

## 8J — the family's remaining contracts (complete)

Azure's dated `api-version` refusals and its `max`-effort rule, the ChatGPT backend's
Codex answers and Copilot's Responses answers; `Responses#map_options` routes by
contract first. Three tables in `options_mapping_spec.cr`. See `../../v44.md`
**Feature 8J**.

## 8K — xAI's option mapping (complete)

`xai_options`/`xai_responses_options` by xAI's catalog rows: no `minimal`/`max`, `none`
where it can disable reasoning, automatic caching, the two tiers, `stop` refused on a
reasoning Grok. Cells: `grok_4_3_sends_xhigh_effort`,
`xai_chat_reasoning_agrees_with_validate`. See `../../v44.md` **Feature 8K**.

## 8L — the provider dialects' option tables (complete)

Every OpenAI-compatible dialect the port carries answers its options in
`src/crig/providers/openai/options.cr`, and each wire dispatches to its own table
(`ChatWire#map_options`, `Responses#map_options`). `Cohere` (Compatibility route)
and `Ollama` keep their own native mappers, which their wires answer first.

- Shared helpers: `listed_reasoning`/`catalog_refusal`/`catalog_effort` read a
  gateway's catalog row (a row that lists no reasoning option is not a check),
  plus `refuse_all` and `automatic_cache`.
- Tables: `llamacpp`, `deepseek`, `xiaomimimo`, `refuse_all` (Mira) — ported by
  the earlier 8L slice — and now `openrouter` (its Chat table *and* its Responses
  contract), `mistral`, `groq`, `together`, `venice`, `moonshot`, `zai`,
  `perplexity` and `minimax`. OpenRouter shares `openrouter_reasoning`,
  `openrouter_cache` and `openrouter_tier` between its two routes, and its
  Responses contract adds the `prompt_cache_options` door for an OpenAI upstream
  that takes one.
- The wire now reads the **resolved** model (`request.model` over the handle's),
  as upstream's `chat_options` does, so a per-request override is judged by the
  model it names.
- Cells: `spec/crig/providers/openai/dialect_options_spec.cr` (20 cells) ports
  `dialect_cells`, `mistral_groq_and_venice_reasoning_agrees_with_validate`,
  `openrouter_off_follows_the_upstream_row` and
  `a_gateway_rig_does_not_know_refuses_every_option`, and characterizes the five
  dialects the pin has no dedicated cell for (together, zai, perplexity, minimax)
  plus Cohere's wire-first answer, the OpenRouter Responses dispatch, the
  per-request override and each dialect's answer read off its own built body.
  The four earlier tables' cells moved there from `options_mapping_spec.cr`.
- The typed provider-option and streaming cells
  (`responses_api/wire/tests/provider_options.rs`,
  `responses_api/streaming/tests.rs`) landed in Phase 9's features 9D/9E
  (`.../wire/provider_options_spec.cr`, `.../wire/streaming_corpus_spec.cr`).

## 8M — the auth collapse and the checklist close-out (complete)

`src/crig/providers/internal/auth.cr` (prompt, failure, handler, `config_dir`) and
`internal/auth/device.cr` (prompt fallback, record cache, expiry) serve ChatGPT and
Copilot; both alias the shared types. Divergence recorded: the browser-WASM fork of
the callback type is gone and a Crystal `Proc` carries no `Sync` bound. `llamacpp`
was already complete (38 ported rows, two specs). Cells:
`spec/crig/providers/internal/auth_spec.cr`, including the two native-auth record
cells (ChatGPT's numeric-or-string interval, Copilot's blank-token refusal). See
`../../v44.md` **Feature 8M**.

## 8N — the agent's `Item(StreamEvent)` adoption (complete)

The agent runtime now speaks the pinned stream vocabulary end to end.

- `StreamedTurnAssembler` (`src/crig/agent/run/streamed_turn_assembler.cr`) is the
  pinned sans-IO accumulator: it ingests `Streaming::Item(Streaming::StreamEvent)`,
  tracks open calls by part (`HoldToolCall` for a call the turn does not allow),
  aggregates text and reasoning per part, applies `Ignored`/`Repaired` at `finish`,
  and counts replayed assistant blocks it had to exclude
  (`excluded_assistant_content`, surfaced as one warning when the turn ends — the
  pin warns on drop, which Crystal has no hook for).
- `StreamedTurnDriver` (`src/crig/agent/run/streamed_driver.cr`) forwards the
  provider's items to the consumer (upstream `MultiTurnStreamItem::stream_item`),
  observes text/reasoning/argument fragments through the hooks first, and replays a
  repaired call's held start and arguments under its replacement name.
- The runner's stream item vocabulary (`src/crig/agent/streaming.cr`) is the core
  `Item(StreamEvent)` beside the pinned lifecycle members; `StreamTextDelta`,
  `StreamReasoningDelta`, `StreamToolCallDelta`, `StreamToolCall` and `StreamUnknown`
  are gone. `ReasoningDelta` is the pinned `{part, delta, aggregated}`, and a
  `StepEvent` fragment carries its `part`.
- `MultiTurnStreamItem` and `MultiTurnStreamingResult` are non-generic (the pin's
  `MultiTurnStreamItem` is), `StreamAssistantItem` carries `Item(StreamEvent)`, and
  `StreamingPromptRequest#send`/`send_async` are retired with the accumulator.
- The v0.43 streaming stack is deleted: `StreamingCompletionResponse`,
  `RawStreamingChoice`, `StreamedAssistantContent`, `RawStreamingToolCall`,
  `ToolCallDeltaContent`, `StreamedUserContent`, `PauseControl`, `MockResponse`,
  `StreamingResult`, `StreamFinal`, `StreamPartId`/`SyntheticIds`/`MintKind` and
  `PartsAccumulator`. `src/crig/streaming.cr` keeps only
  `Streaming.parse_partial_arguments`. The dead halves of
  `providers/internal/openai_chat_completions_compatible.cr` (the untracked SSE
  processor and its tool-call finalizers) went with them; `finish_reason`,
  `native_finish_reason` and the in-band error envelope reader stay.
- Cells: `spec/crig/agent/streamed_unknown_payload_spec.cr` ports upstream
  `decode_outcome_matrix_is_total_and_no_shape_is_silent` (the fixture matrix of
  unknown payloads) and pins an ignored call staying out of the turn;
  `streamed_delta_dispatch_spec.cr` rewrites its cells onto the pinned item
  vocabulary (fragments stream live for an allowed call, are held and dropped for
  a retried one, and are replayed under a repaired name);
  `native_tool_stream_spec.cr` and `cohere/native_public_spec.cr` read real wires
  through the new vocabulary; `streamed_turn_spec.cr` and
  `streamed_invalid_recovery_spec.cr` characterize the assembler on native items.
  `spec/crig/streaming_spec.cr` and `spec/crig/streaming/canonical_model_spec.cr`
  were specs of the retired types and retired with them; every behavior they
  asserted (fold order, per-part accumulation, the partial response) is pinned by
  `spec/crig/operation/{completion,indexed_writer}_spec.cr`.
- Examples and the CLI chatbot moved from `stream_prompt(...).send` to
  `send_items` + `Crig.stream_to_stdout(MultiTurnStreamingResult)`;
  `examples/ollama_streaming_pause_control.cr` demonstrated the retired
  `PauseControl` and is retired.

## Then the phase's registered deferrals (in `v44.md` Phase 8)

- **The typed provider-option and streaming cells**
  (`responses_api/wire/tests/provider_options.rs` and
  `responses_api/streaming/tests.rs`) — closed in Phase 9 (features 9D/9E); all
  48 rows are `ported` in the ledger.

## Evidence

- Gates at the 8L completion commit: `make format`, `make lint` (792 files),
  `make test` (5,488 examples), `make inventory` (4,066 rows; 3,669 ported / 167
  divergences / 230 missing; ceiling 226), plus
  `crystal build src/crig.cr --no-codegen`. 8L specs:
  `spec/crig/providers/openai/dialect_options_spec.cr` (20 cells).
- Gates at the 8N commit (the agent's item adoption): `make format`, `make lint`
  (792 files), `make test` (5,469 examples), `make inventory` (4,066 rows), plus
  `crystal build src/crig.cr --no-codegen`. 8N specs:
  `spec/crig/agent/streamed_unknown_payload_spec.cr` (new),
  `streamed_delta_dispatch_spec.cr`, `streamed_turn_spec.cr`,
  `streamed_invalid_recovery_spec.cr`, `native_tool_stream_spec.cr`,
  `multi_turn_stream_item_spec.cr` and the agent suites.
- Gates at the 8L commit (`8133cb2`, the four dialect tables): `make format`,
  `make lint` (796 files), `make test` (5,515 examples), `make inventory` (4,066 rows;
  3,665 ported / 167 divergences / 234 missing; ceiling 230), plus
  `crystal build src/crig.cr --no-codegen`.
- Gates at the native-auth record cells (`13965c4`): 796 files, 5,511 examples, the
  same rows (the ratchet moved 232 → 230 there).
- Gates at the 8M commit (`5ad14ac`): 796 files, 5,509 examples, 4,066 rows (3,663
  ported / 167 divergences / 236 missing; ceiling 232), plus
  `crystal build src/crig.cr --no-codegen`.
- Gates at the 8K commit: `make format`, `make lint` (794 files), `make test` (5,505 examples), `make inventory`
  (4,066 rows; 3,663 ported / 167 divergences / 236 missing; ceiling 232), plus
  `crystal build src/crig.cr --no-codegen`.
- Gates at the 8J commit: `make format`, `make lint` (794 files), `make test` (5,502 examples), `make inventory`
  (4,066 rows; 3,661 ported / 167 divergences / 238 missing; ceiling 234), plus
  `crystal build src/crig.cr --no-codegen`.
- Gates at the 8I commit: `make format`, `make lint` (794 files), `make test` (5,499 examples), `make inventory`
  (4,066 rows; 3,660 ported / 167 divergences / 239 missing; ceiling 235), plus
  `crystal build src/crig.cr --no-codegen`.
- 8I specs: `spec/crig/providers/openai/options_mapping_spec.cr`, and the OpenAI
  rows in `spec/crig/completion/option_matrix_spec.cr`.
- Gates at the 8H commit: `make format`, `make lint` (793 files), `make test` (5,490 examples), `make inventory`
  (4,066 rows; 3,654 ported / 167 divergences / 245 missing; ceiling 241), plus
  `crystal build src/crig.cr --no-codegen`.
- 8H spec: `spec/crig/providers/openai/options_check_spec.cr` (12 cells).
- Gates at the 8G commit: `make format`, `make lint` (792 files), `make test` (5,478 examples), `make inventory`
  (4,066 rows; 3,642 ported / 167 divergences / 257 missing; ceiling 253), plus
  `crystal build src/crig.cr --no-codegen`.
- 8G specs: `spec/crig/providers/openai/wire/{responses_raw_capture,
  responses_media_matrix}_spec.cr`.
- Gates at the 8F commit: `make format`, `make lint` (792 files), `make test` (5,476
  examples), `make inventory` (4,066 rows; 3,640 ported / 167 divergences / 259 missing;
  ceiling 255), plus `crystal build src/crig.cr --no-codegen`.
- 8F specs: `spec/crig/providers/openai/responses_api/{websocket,websocket_conformance,
  websocket_script}_spec.cr`; `responses_content_part_spec.cr` keeps the decoder cell.
- Gates at the 8E commit: `make format`, `make lint` (793 files), `make test` (5,487
  examples), `make inventory` (4,066 rows; 3,638 ported / 167 divergences / 261 missing;
  ceiling 257), plus `crystal build src/crig.cr --no-codegen`.
- 8E specs: `spec/crig/providers/copilot/wire_spec.cr`; the six Copilot provider
  specs and `small_providers_spec.cr` stay green.
- Gates at the 8D commit: `make format`, `make lint` (791 files), `make test` (5,485
  examples), `make inventory` (4,066 rows; 3,637 ported / 167 divergences / 262 missing;
  ceiling 257; the ratchet in `ledger_triage_spec.cr` moved with it), plus `crystal build src/crig.cr --no-codegen`.
- 8D specs: `spec/crig/providers/openai/wire/chat_reported_spec.cr` (the 12
  `reported/tests.rs` cells) and
  `spec/crig/providers/openai/wire/chat_wire_corpus_spec.cr` (the 11 remaining
  `chat/tests.rs` cells); `chat_encode_spec.cr` lost the retired refusal cell.
- Gates at the 8C commit: `make format`, `make lint` (791 files), `make test` (5,463
  examples), `make inventory` (4,066 rows; 3,614 ported / 167 divergences / 285 missing;
  ceiling 280), plus `crystal build src/crig.cr --no-codegen`.
- 8C specs: `spec/crig/providers/openai/wire/chat_request_parts_spec.cr`,
  `spec/crig/providers/openai/gpt6_chat_tools_spec.cr`,
  `spec/crig/providers/openai/mixed_user_content_spec.cr`,
  `spec/crig/providers/openai/{chat_output_cap,response_format_deferral,image_tool_result_gate}_spec.cr`,
  `spec/crig/providers/openai/wire/chat_passthrough_tools_spec.cr`.
- 8B specs: `spec/crig/providers/openai/wire/dto_merge_spec.cr`.
