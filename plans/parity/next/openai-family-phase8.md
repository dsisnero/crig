# Phase 8 record: the OpenAI family

**Status: 8A–8C complete (2026-12-04). 8D (the Chat wire corpus) and the phase's
registered deferrals remain.** Pin: rig-core v0.44.0
(`2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`).

## Resume

Read `../../parity.md` **Where we are** / **Pick up here**, run the four gates with
`CRYSTAL_CACHE_DIR` off the repo volume, then execute 8D. Never stage the unrelated
`.env.enc.json` or `shard.lock` changes. The family's checklist and deferrals live in
`../../v44.md` Phase 8.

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

## 8D — the Chat wire corpus (next)

Both groups exercise the native path built in 8C. Port implementation to check first:
`wire/chat/reported.cr` (whole-block citations and reported USD costs), `wire/chat/decoder.cr`
and `wire/chat/stream_decoder.cr`; reply frames go through the production wire, request
bodies through `openai_chat_body` / a driver encode.

**A. `providers/openai/wire/chat/reported/tests.rs` — 12 cells** (all `missing`):
`perplexity_cites_its_url_list_and_reports_its_cost`,
`a_perplexity_stream_cites_its_url_list_once`,
`a_cited_turn_replays_unchanged`, `venice_cites_its_web_search_and_reports_its_cost`,
`a_venice_stream_reports_its_cost`,
`openrouter_reports_its_cost_on_both_reply_shapes`,
`url_citations_cite_the_whole_text_on_both_reply_shapes`,
`mistral_references_cite_the_text_before_them`, `zai_cites_its_web_search`,
`xai_cost_ticks_are_dollars`, `a_gateways_cost_chunk_is_the_turns_cost`,
`a_top_level_cost_reads_as_a_string_or_a_number`.

- Recorded replies/streams: the pin's corpus at
  `vendor/rig/crates/rig-cassette/fixtures/cassettes/{perplexity,venice,openrouter}/…`
  (e.g. `perplexity/agent/completion_smoke`,
  `perplexity/raw_stream_capture_matrix/stream_raw_exposes_terminal_usage_and_object`).
  The port reads the vendor corpus in place through `Crig::Cassette`
  (`spec/support/cassette/corpus.cr`; `Crig::Cassette.load(name)`, and
  `Crig::Cassette.replay` for a client). A recording the pin stops carrying gets a local
  copy under `spec/cassettes/` (see its README) — do not delete the cell.
- The cells without a recording (the url_citation shapes, Mistral `reference` chunks,
  Z.AI `web_search`, xAI `cost_in_usd_ticks`, a gateway's top-level `cost`) are hand-built
  frames, like the existing `spec/support/openai_chat_stream.cr` helpers
  (`chat_text`/`chat_call`/`chat_finish`).
- Each cell checks the streamed fold and the unary document it rebuilds give the same
  citations and cost.

**B. `providers/openai/wire/chat/tests.rs` — 11 cells** (all `missing`):
`the_done_sentinel_without_a_finish_fails`, `the_done_quirk_ends_a_text_turn_as_a_stop`,
`the_done_quirk_ends_a_tool_call_turn_as_tool_calls`,
`the_done_quirk_still_fails_a_stream_with_no_chunk`,
`the_done_quirk_does_not_end_a_stream_without_the_sentinel`,
`a_gateway_may_answer_with_a_bare_string`, `the_streamed_raw_reads_back_as_the_unary_document`,
`openrouter_gets_a_placeholder_for_a_file_id_document`,
`a_streamed_reasoning_detail_keeps_its_id_format_and_kind`,
`foreign_call_ids_are_normalized_the_way_pi_does`,
`malformed_and_unknown_calls_are_never_dropped_silently`.

- The done-quirk family is partly covered already (`spec/crig/providers/openai/wire/chat/
  native_decoder_spec.cr` builds `Quirks.new(done_without_finish_reason: true)`), so start
  from what exists and close each row only with a cell that asserts the pinned behavior.
- The recorded pairs come from the same vendor corpus; the rest are the
  `openai_chat_stream.cr` frame helpers.

## Then the phase's registered deferrals (in `v44.md` Phase 8)

1. **Legacy model stream API** (Phase 6 slice 29): pinned shared `Model<Responses>::stream`
   is the native core stream; the ChatGPT/OpenAI/Copilot public wrappers still return the
   legacy choice adapter. Migrate constructors/model returns and real callers together;
   keep the native driver parity, header/auth/request captures and
   `spec/crig/providers/openai/responses_api/websocket_spec.cr` green. The typed WebSocket
   parser (`responses_api/frames.cr`/`streaming.cr`) adopts the raw classifier and indexed
   decoder here, not a growing typed enum.
2. **Remaining typed Responses API** (Phase 6 slice 21): pinned
   `responses_api/mod.rs::{input,base,responses_request}` replaces
   `InputItem`'s issuer/positional serialization, `responses_api/request_builder.cr` and the
   public typed `CompletionRequest`/WebSocket request path. Keep the native wire/media/tool
   suites and the listed `responses_*` specs green.
3. **Copilot configuration/wire API storage** (Phase 6 slice 24): pinned
   `providers/copilot/wire.rs::{CopilotConfig,CopilotWire,from_auth}` and the manual-wrapper
   serde cell replace the public Client/CompletionModel/builder stand-ins; rebuilding the
   model per call is not an accepted divergence. Keep the `copilot/*_spec.cr` set green.
4. **Remaining checklist items**: `chatgpt`/`copilot` auth collapse (#2667, record the wasm
   fork divergence and move the device records to `internal/auth/device.rs`), and
   `llamacpp` extension/options wiring with its folded `completion/tests.rs`.

## Evidence

- Gates at the 8C commit: `make format`, `make lint` (791 files), `make test` (5,463
  examples), `make inventory` (4,066 rows; 3,614 ported / 167 divergences / 285 missing;
  ceiling 280), plus `crystal build src/crig.cr --no-codegen`.
- 8C specs: `spec/crig/providers/openai/wire/chat_request_parts_spec.cr`,
  `spec/crig/providers/openai/gpt6_chat_tools_spec.cr`,
  `spec/crig/providers/openai/mixed_user_content_spec.cr`,
  `spec/crig/providers/openai/{chat_output_cap,response_format_deferral,image_tool_result_gate}_spec.cr`,
  `spec/crig/providers/openai/wire/chat_passthrough_tools_spec.cr`.
- 8B specs: `spec/crig/providers/openai/wire/dto_merge_spec.cr`.
