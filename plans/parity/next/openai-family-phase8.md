# Phase 8 record: the OpenAI family

**Status: 8A–8E complete (2026-12-05). The phase's registered deferrals
remain.** Pin: rig-core v0.44.0
(`2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`).

## Resume

Read `../../parity.md` **Where we are** / **Pick up here**, run the four gates with
`CRYSTAL_CACHE_DIR` off the repo volume, then start the first registered deferral.
Never stage the unrelated `.env.enc.json` or `shard.lock` changes. The family's
checklist and deferrals live in `../../v44.md` Phase 8.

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
3. **Remaining checklist items**: `chatgpt`/`copilot` auth collapse (#2667, record the wasm
   fork divergence and move the device records to `internal/auth/device.rs`), and
   `llamacpp` extension/options wiring with its folded `completion/tests.rs`.

## Evidence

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
