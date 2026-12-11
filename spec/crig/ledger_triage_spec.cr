require "../spec_helper"

# The v0.43 re-base could match only so much: a row whose symbol was new to
# this release, or whose key the two baselines spell ambiguously, carries a
# marker in its note saying it still needs triage — "New in v0.43 (absent from
# the v0.42 ledger baseline): triage against spec/crig/**" or "New key in
# v0.43; candidates from the v0.42 ledger". Triaging a row replaces that marker
# with evidence: the module and the landed cell that covers it, or a work item
# in the phase that owns the gap (`plans/v43.md` Phase 13).
#
# The count is a **ratchet**: it can only fall, so the ledger cannot gain
# un-triaged rows while the drain is in progress, and a row that is re-pointed
# without losing its marker still reads as outstanding work.
#
# 1,293 → 1,246 with the `WireIds` family and the four adapter-pair cells
# (`spec/crig/providers/internal/wire_ids_spec.cr`,
# `spec/crig/providers/adapter_pairs_spec.cr`), → 1,239 with the completion
# response's plain-value accessors (`spec/crig/completion/plain_value_spec.cr`),
# → 1,237 with the request's shadowed typed fields
# (`spec/crig/completion/shadowed_typed_fields_spec.cr`), → 1,173 with the
# request builder's plain-value cells, → 1,159 with the rest of
# `src/completion/`, → 1,130 with the wire fold's writer surface, → 1,071 with
# the tool-context cluster, → 1,037 with the Cohere family, → 1,004 with the
# Copilot family, → 959 with the Anthropic family, → 949 with Gemini's module and
# caching surfaces (`spec/crig/providers/gemini/text_signature_spec.cr`), then
# → 928 with Gemini's cached-content surface
# (`spec/crig/providers/gemini/cached_content_spec.cr`), then → 862 with Gemini's
# model-listing wires, its completion/cached-request cells, and the rest of the
# family registered in Phase 9 (`spec/crig/providers/gemini/wire/models_spec.cr`),
# then → 837 with OpenAI's chat-completions family: the image tool-result gate,
# the request's planned tool ids
# (`spec/crig/providers/openai/wire/chat_tool_ids_spec.cr`), the video part
# (`spec/crig/providers/openai/chat_video_part_spec.cr`), structured reasoning
# replay (`spec/crig/providers/openai/wire/chat_reasoning_detail_replay_spec.cr`)
# and the mapping rows behind them, then → 785 with OpenAI's Responses family:
# its frame classification and streamed restatements
# (`spec/crig/providers/openai/responses_api/streaming_classification_spec.cr`,
# `.../streaming_restatement_spec.cr`), the request's planned tool ids
# (`spec/crig/providers/openai/responses_tool_ids_spec.cr`), the websocket close
# reason and the wire's own strict tool, then → 697 with OpenAI's `wire*`
# family: its configuration surface, the dialect table's regional rows, the
# non-chat wires and the rerank shape
# (`spec/crig/providers/openai/wire/rerank_wire_spec.cr`), with the
# route-dispatching wire and the dialect hooks registered in Phase 9, then → 640
# with the provider registry: its credential-free half landed
# (`src/crig/providers/registry/`, `spec/crig/providers/registry_spec.cr`) and
# its live half is registered in Phase 12, then → 587 with the error taxonomy:
# every kind, verdict and report row names its counterpart, with two tool
# retryability cells added (`spec/crig/tool/retryability_spec.cr`), then → 514
# with the effect key grammar (`src/crig/effect/`,
# `spec/crig/effect/key_grammar_spec.cr`) and the effect bus registered in
# Phase 12, then → 438 with the serve group: the driver policy landed
# (`spec/crig/serve/serving_policy_spec.cr`) and the erased-handler runtime is
# registered in Phase 12, then → 359 with the observe group: its vocabulary
# landed (`src/crig/observe/{stage,emitter,reason}.cr`,
# `spec/crig/observe/vocabulary_spec.cr`), the adapter half mapped, and the
# observation log registered in Phase 12, then → 314 with the wire group: the
# shared wire model's data shapes and the `Secret` contract all map, and the four
# Rust type-system devices are documented as `partial`, then → 297 with the
# VoyageAI family: both wires, their options and their decoders all map, then
# → 265 with the Ollama family: its embedding and model-listing wires landed and
# its tool-call identity round trip was fixed
# (`spec/crig/providers/ollama/wire/non_chat_wires_spec.cr`,
# `spec/crig/providers/ollama/wire/chat_tool_identity_spec.cr`), then → 244 with
# the provider stragglers: OpenRouter's, llama.cpp's and Mistral's remaining rows
# all map, and the `internal` family's `LogTarget`/`trace_json` landed as the
# port's trace targets (`src/crig/providers/internal/log_target.cr`,
# `spec/crig/providers/internal/trace_json_spec.cr`) with every wire upstream
# calls it from, then → 186 with the `src/client/*` sweep (58 rows: the env
# reader's present-but-not-Unicode refusal with its two cells, the eight
# `client/tests.rs` cells in `spec/crig/client/config_json_spec.cr`, and the rest
# mapped or registered), then → 148 with the driver group (`driver.rs`'s reply
# vocabulary and model mapped, with `Opened#with_frames` added so a wrapping
# transport cannot drop a reply's facts; `driver/local.rs` and
# `driver/dyn_model.rs` registered in Phase 12; the three `driver/tests.rs` cells
# mapped to the specs that already held them).
#
# → 128 with the `streaming` event vocabulary: all 21 rows were stale, the whole
# vocabulary (`Transcript`, `Item`, `PartKind`, `SequenceError`, `StreamEvent`)
# and its seven cells having landed earlier — but probing it against upstream's
# serde derive found one real divergence, an item with no `value` silently
# accepted as a null payload, which is now `Shape` (`refuses an item that carries
# no value`), then → 113 with `provider_response`: the rows all mapped, but the
# stored form accepted a record naming `headers` and a status no HTTP response
# can have (upstream is `deny_unknown_fields` over an `http::StatusCode`), and
# `with_headers(nil)` could not clear a capture, so the wire gained an explicit
# codec and structural equality (`spec/crig/provider_response_wire_spec.cr`),
# then → 96 with `telemetry` and `id`: the span vocabulary mostly mapped, but a
# modality span recorded system instructions it never declared (upstream's
# `modality_spans_ignore_system_instructions`, which failed first), and a
# `Driver::Model` over an embeddings wire could not back a vector store because it
# had no `embed_text` (`spec/crig/telemetry/embedding_seam_spec.cr`). `id` mapped
# whole. Then → 83 with `embeddings` and `vector_store`: 22 rows verified, **no
# behavioral gap** — the distance reductions, the image helpers and the in-memory
# store already matched upstream, so the pass only strengthened the image
# document cell to the exact cross-implementation digest (two implementations
# that spell it differently make the same image two documents), then → 73 with
# `operation`: `Whole`/`Traced`/`Stamped` and the reasoning-provenance cells all
# mapped, and the one gap was `Embedded::over` — the constructor that reads a
# fold's provider and declared width off the call it belongs to, which both the
# embedding and image-embedding operations had been restating inline
# (`spec/crig/operation/embedded_over_spec.cr`, red first), then → 60 with the
# small root files: `to_canonical_string` landed (compact JSON, keys sorted at
# every depth, so identical content encodes to identical bytes — Crystal's `Hash`
# iterates in insertion order, and a reordered request is a prompt-cache miss and
# an unreplayable recording), and the media response constructors, the retired
# `Normalize*Response` traits and the encode-failure cells all mapped, then → 49
# with the websocket script: the `WebSocketConnection` seam let a scripted peer
# drive a real session, and compiling that path for the first time exposed four
# bugs in it (a `from_json` round trip on a type with no stored-form constructor,
# two module functions called as methods, a payload read off the wrong type with
# no terminal check, and a zero-capacity channel that deadlocked a synchronous
# peer), and → **0** with the last four groups: `observe`'s three rows and the
# observation comparison are registered in Phase 12 with the observation log,
# `test_utils`'s 28 are recorded against the port's own support files (unported by
# design), and the upstream test corpus's 14 are recorded in Phase 13's adoption
# item — two of them (`websocket_off_runtime`) are the scripted-session cells.
#
# **The drain is complete: no row carries a triage marker.** The ceiling is 0 and
# the cell below still refuses a marker, so one cannot come back.
#
# **The v0.44.0 re-base re-opened it at 1,738, deliberately.** The pin moved to
# v0.44.0 (2d1071e0) and the discovery finds 4,066 ids there: 2,319 carried over
# untouched, 9 moved (the row keeps its decision and records
# `Moved upstream in v0.44: was <old id>`), and **1,738 ids the current ledger had
# never seen**. They are `missing` with the phase that owns the file in the note
# (`registered in plans/v44.md Phase N`) plus this marker, so the ceiling records
# exactly what the re-base could not decide: a v0.44 id that v0.43 spelled in
# another place or shape (1,754 v0.43 ids are gone from the pinned tree —
# their record is `plans/inventory/v44_delta_symbols.tsv`). Draining the bucket is
# the v0.44 phases' work: a row leaves it by pointing at the cell that already
# covers the behavior (most of these are renamed discovery ids, not new gaps) or
# by naming the gap it stands for. Lower this ceiling in the commit that drains
# rows; it can only fall. 1,738 -> 1,730 with Phase 1's cost slice
# (`src/completion/request.rs`'s `Cost` and the `Usage` cost rule:
# `src/crig/completion/cost.cr`, `usage.cr`, `spec/crig/completion/cost_spec.cr`,
# which also re-pointed `func::is_reported` at `usage.cr` after the move), and
# 1,730 -> 1,729 with the vector-search surface (`#2683`: the samples ceiling is
# a typed request error, pinned by `samples_out_of_range_is_a_non_retryable_request_error`),
# and 1,729 -> 1,704 with Phase 2's options vocabulary: the twenty-five
# `src/completion/options.rs` rows for `GenerationOptions`, its enums and
# `UnsupportedOption` now name `src/crig/completion/options/*.cr` and
# `spec/crig/completion/generation_options_spec.cr` (`func::fields` stays, because
# `OptionFields` is the next slice's).
#
# A correction worth keeping: the `src/client/*` commit drained 58 marker rows
# but left this ceiling at 244. It is a ratchet — a drain lowers it in the same
# commit — so it was lowered here, with both drops accounted for.
#
# 1,687 -> 1,684 with Phase 3's catalog variant: `ProviderId::catalog` and
# `is_registered` now name `src/crig/providers/registry/{provider_id,catalog_only}.cr`,
# and `a_catalog_only_id_describes_itself_and_round_trips` names the cell that
# covers it (`spec/crig/providers/registry_spec.cr`). Then 1,684 -> 1,654 with
# Phase 3's catalog itself: the ten `src/catalog/mod.rs` rows, the eight
# `src/catalog/spec.rs` types (its `validate`/`refusal` half is the next slice)
# and eleven `src/catalog/tests.rs` cells now name `src/crig/catalog/` and the
# four specs under `spec/crig/catalog/`. Then 1,654 -> 1,647 with that
# validation half: `ModelSpec#validate`, the two `refusal` doors and their two
# upstream cells name `src/crig/catalog/{model_spec,reasoning_support,cache_support}.cr`
# and `spec/crig/catalog/validation_spec.cr`. Then 1,647 -> 1,645 with the two
# constants #2704 adds (`DEEPSEEK_FLASH`, `GEMINI_3_8_FLASH`), which guarantee 4's
# walk resolves in the catalog. Then 1,645 -> 1,633 with Phase 3's slice 4:
# `ConnectError`, `ModelSelector`, its `provider_ref` door, the two
# `ProviderConfig#base_url`/`#with_base_url` rows and six `registry/tests.rs`
# cells now name `src/crig/providers/registry/{connect_error,model_selector,connect,provider_config}.cr`
# and the two specs beside them. Then 1,633 -> 1,631 with the phase's last two
# items: #2691's `AnthropicConfig.with_key` and the verify-rejection cell. Then
# 1,631 -> 1,627 with the catalog-priced cost path: the four
# `operation/completion/tests.rs` cost cells the Phase 5 registration carried now
# name `src/crig/operation/priced.cr` and `spec/crig/operation/completion_cost_spec.cr`.
# Then 1,627 -> 1,611 with Phase 4's first slice: the provider-options
# vocabulary (`const::SHARED`, `OptionsError`, the five `ProviderOptions` rows,
# `ExtensionOptions`) and eight of its cells now name
# `src/crig/completion/options/{provider_options,extension_options,options_error}.cr`
# and `spec/crig/completion/provider_extension_spec.cr`. The two marker traits and
# the extras cells stay in the bucket: they have no consumer until the first real
# provider extension lands.
# Then 1,611 -> 1,587 with Phase 4's first provider extension, Groq's: its
# seventeen declarations and seven cells now name
# `src/crig/providers/groq/extension.cr` and the two specs. The conformance walk
# reads the marker's three names, which is what turns `ProviderExtension` from a
# declaration into a checked convention.
# Then 1,587 -> 1,553 with Phase 4's second provider extension, llama.cpp's: its
# twenty declarations and fourteen cells now name
# `src/crig/providers/llamacpp/extension.cr` and its spec.
# Then 1,553 -> 1,453 with Phase 4's third, OpenAI's: its eighty-one declarations
# and nineteen of its twenty-one cells now name
# `src/crig/providers/openai/extension.cr`, `extension/{chat,responses}.cr`,
# the reused enums in `src/crig/providers/openai/responses_api.cr` and
# `spec/crig/providers/openai/extension_spec.cr`. The two cells that stay are
# registered: the model-fact body check needs `check_body`/`catalog_refusals`
# (this phase's OpenAI options slice) and the streamed-extras parity needs
# Phase 5's one `raw` shape.
# Then 1,453 -> 1,370 with Phase 4's fourth, OpenRouter's: its sixty declarations
# and twenty-three of its twenty-five cells now name
# `src/crig/providers/openrouter/extension.cr` and its spec — with
# `src/crig/providers/openrouter/completion.cr` (and
# `provider_preferences_spec.cr`) carrying the thirty-seven rows for the routing
# vocabulary the port already had, which the extension reuses. The two cells that
# stay are registered: the streamed-extras parity (Phase 5) and the
# mapped-effort merge (Phase 11's read-through).
#
# → 1,313 with Anthropic's extension: all forty-three of its declarations (the
# marker replacing the empty v0.43 `AnthropicExt`, the options and their shared
# section, the five enums, the nine remaining types, `CacheCreation` as the usage
# decode's own type, and every setter) plus thirteen of its sixteen cells, and
# `claude_spec` — the spelling rule the refusal check reads — with the catalog
# lookup `spec` beside it. The three cells that stay are registered: the history
# container (Phase 10, on Phase 6's opaque blocks), the mapped-effort merge into
# `output_config` (Phase 10), and the response's `ReplyExtras` door (Phase 5).
# Then 1,313 -> 1,197 with Phase 4's seventh, Gemini's: all eighty-nine of its
# declarations and twenty-seven of its thirty-three cells, with eleven
# declarations pointed at the vocabulary the family already had
# (`SafetySetting`, `ResponseModality`, `ImageConfig`,
# `CitationMetadata`/`CitationSource`, `LogprobsResult`'s two candidate types and
# `Interactions::AgentConfig`/`ThinkingSummaries`/`SpeechConfig`/
# `InteractionStatus`), which the slice extended with the spellings and builders
# upstream's types state. The six cells that stay are one registration: Phase 9,
# whose wire owns the mapped reasoning, the request's temperature, the
# `safetySettings` null, `agent` replacing `model`, `continues_stored` and the
# resume wire's refusal.
# Then 1,197 -> 1,191 with Phase 4's eighth, Xiaomi MiMo's: its five extension
# declarations and the provider name its marker reports, with both of its cells
# registered in Phase 5 — they read their extras off a response's `ReplyExtras`
# door, and the reads themselves are pinned by two cells in
# `spec/crig/providers/xiaomimimo/extension_spec.cr`.
# Then 1,191 -> 1,184 with Phase 4's ninth, DeepSeek's: its five extension
# declarations, the provider name its marker reports, and its options cell. The
# two cells that stay are Phase 5's — one reads off the response door, the other
# is in the streamed-extras parity list — and the read itself is pinned by
# `spec/crig/providers/deepseek/extension_spec.cr` meanwhile.
# Then 1,184 -> 1,176 with Phase 4's tenth, Perplexity's: its seven extension
# declarations and the provider name its marker reports. Both of its cells stay
# in Phase 5 (the unary one reads off the response door and checks a foreign
# marker, the streamed one is in the parity list), and the read is pinned by the
# same recording's cell in `spec/crig/providers/perplexity/extension_spec.cr`.
# Then 1,176 -> 1,166 with Phase 4's eleventh, ChatGPT's: its seven extension
# declarations, the provider name its marker reports (whose row used to cite a
# directory) and both of its cells, which need no door.
# Then 1,166 -> 1,159 with Phase 4's twelfth, Copilot's: its seven extension
# declarations, with all three of its cells in Phase 5 (two read off the response
# door — one on each route — and the third is the streamed parity) and their
# reads pinned against the same recordings in
# `spec/crig/providers/copilot/extension_spec.cr`.
# Then 1,159 -> 1,149 with Phase 4's thirteenth, xAI's: its seven extension
# declarations and three of its six cells (both routes' `prompt_cache_key` and its
# reserved-leaf walk). The other three stay in Phase 5 — two read off the response
# door and the third folds a hand-built stream — with their reads pinned against
# the same recordings and a built reply in
# `spec/crig/providers/xai/extension_spec.cr`.
# Then 1,149 -> 1,131 with Phase 4's fourteenth, Together AI's: its eleven
# extension declarations, the provider name its marker reports, and six of its
# seven cells (all five options at the top level plus the reserved-leaf walk).
# The one that stays is Phase 5's — it reads off the response door — with its read
# pinned by `spec/crig/providers/together/extension_spec.cr`.
# Then 1,131 -> 1,115 with Phase 4's fifteenth, Moonshot's: its twelve extension
# declarations, the provider name its marker reports, and three of its six cells
# (`prompt_cache_key`, the reserved-leaf walk and the field-setter law). Two of the
# remaining three are Phase 5's response door and the third is Phase 11's mapped
# thinking type, each with its portable half pinned in
# `spec/crig/providers/moonshot/extension_spec.cr`.
# Then 1,115 -> 1,096 with Phase 4's sixteenth, Azure OpenAI's: its fourteen
# extension declarations, the provider name its marker reports, and four of its
# five cells. The one that stays is Phase 5's response door, with its read pinned
# against the same Copilot recording in
# `spec/crig/providers/azure/extension_spec.cr`.
# Then 1,096 -> 1,078 with Phase 4's seventeenth, MiniMax's: its thirteen
# extension declarations, the provider name its marker reports, and four of its
# six cells (both routes' option cells plus the reserved-leaf walk and the
# field-setter law). The two that stay are Phase 5's response door, their reads
# pinned in `spec/crig/providers/minimax/extension_spec.cr`.
# Then 1,078 -> 1,059 with Phase 4's eighteenth, Z.AI's: its thirteen extension
# declarations, the provider name its marker reports, and five of its eight
# cells (the three top-level options, the reserved-leaf walk and the
# field-setter law). Three stay registered — two in Phase 5 (the response door)
# and one in Phase 8 (the mapped `thinking` type this route's wire writes) — with
# their reads pinned in `spec/crig/providers/zai/extension_spec.cr`.
# Then 1,059 -> 1,037 with Phase 4's nineteenth, Mistral's: its fourteen
# extension declarations, the provider name its marker reports, and seven of its
# nine cells (all six options plus the reserved-leaf walk). The two that stay are
# Phase 5's (the response door, and the streamed parity that needs this phase's
# one `raw`), with the unary read pinned against the same recording in
# `spec/crig/providers/mistral/extension_spec.cr`.
# Then 1,037 -> 1,010 with Phase 4's twentieth, Cohere's: its eighteen extension
# declarations, the provider name its marker reports, and eight of its eleven
# cells (the five native options, the reserved-leaf walk, the raw-above-typed law
# and the extras read from a built reply). Three stay registered in Phase 10 —
# this provider's wire phase — because each needs the Compatibility API route
# this build does not have yet; the shared and section-partitioning halves are
# pinned in `spec/crig/providers/cohere/extension_spec.cr`.
# Then 1,010 -> 974 with Phase 4's twenty-first, Venice's: its twenty-three
# extension declarations (nine of them **reused** from the family as it stood —
# `WebSearchMode`, `VeniceParameters` and its setters — and the echo, citation and
# cost types re-pointed the same way), the provider name its marker reports, and
# twelve of its fourteen cells. `extras_from_a_unary_recording` stays in Phase 5
# with its read pinned against the same recording, and its streamed twin was
# already registered there.
# Then 974 -> 937 with Phase 4's twenty-second and last, Ollama's: its
# twenty-five extension declarations and twelve of its sixteen cells (the eight
# model parameters, both top-level knobs, the reserved-leaf walk and the extras
# read from a record built as upstream builds it). Four stay registered — three in
# Phase 10, which owns its `/v1` route and its mapped generation options, and
# `raw_beats_typed` in Phase 5, because its raw `num_ctx` lands inside `options`
# only once the wire states `RawAt::Split` — with their portable halves pinned in
# `spec/crig/providers/ollama/extension_spec.cr`.
# Then 937 -> 918 with Phase 5's first slice, the `ReplyExtras` door
# (`CompletionResponse#extras`/`extras_lossy` over a reply's own provider, api and
# document): nineteen registered cells drained — every unary `extras_from_*` and
# the two `extras_read_the_messages_stop_fields` pairs — in
# `spec/crig/completion/reply_extras_door_spec.cr`. The streamed parity cells stay
# until the reassembler lands.
# Then 918 -> 902 with Phase 5's fourth slice, the OpenAI Responses document: the
# first family rebuild, its eleven cells (`.../responses_api/document_spec.cr`),
# the classifier the decoder and the document share, and the three `wire/document.rs`
# rows the mechanism landed two slices earlier but had not yet drained.
# Then 902 -> 898 with Phase 5's fifth slice, Cohere's native chat document: its
# fold, the three cells that rebuild a reply from a stream, and the event
# vocabulary the document needed (`citation-start`, `citation-end`,
# `tool-plan-delta`, `debug`) on upstream's list.
# Then 898 -> 889 with Phase 5's sixth slice, Anthropic's Messages document: the
# rebuild, its seven cells (every Messages dialect included), the shared
# `Operation::Completion.merge` the deltas fold through, and the `fallback`
# content block the document has to keep.
# Then 889 -> 881 with Phase 5's seventh slice, Gemini's Interactions document:
# the rebuild, its six cells, the shape-only route (`InteractionsFrame.route`)
# its document reads, and the decoder's interim native record it retires.
# Then 881 -> 868 with Phase 5's eighth slice, Gemini's GenerateContent document:
# the rebuild, its three declarations, its eight cells, upstream's
# `GenerateContentChunk` (which the document now reads verbatim) and the second
# interim record it retires.
# Then 868 -> 853 with Phase 5's ninth slice, the OpenAI Chat document: the
# rebuild and its fourteen cells, on every Chat dialect, plus the third interim
# record it retires.
# Then 853 -> 852 with Phase 5's tenth slice, Cohere's router: the one
# reassembler that hands each frame to the API whose shape it has.
# Then 852 -> 845 with Phase 5's eleventh slice, the one `raw` shape: the parity
# harness, its two declarations and its four cells.
# Then 845 -> 836 with Phase 5's twelfth slice, the nine streamed-extras parity
# cells (each folds one turn both ways and compares the typed extras).
# Then 836 -> 834 with Phase 5's thirteenth slice, the driver's one-step fold: the
# interim decoder-record channel retired and the two document cells it makes true.
# Then 834 -> 831 with Phase 5 slice 16: the out-of-tree document cell is
# ported; runtime/replay guards are explicitly triaged into Phase 6, whose
# Origin and replay APIs they require. Those two rows remain missing.
# Then 831 -> 827 with Phase 5 slice 17: Ollama's raw-above-typed cell
# and three native-body cells, with shared merge ownership fixed for retries.
# Then 827 -> 769 with Phase 5 slice 18: the original 57 rows plus one
# Copilot stream-extras row with different registration wording. One existing
# final-value test is proven and the Copilot sparse-usage regression is fixed;
# 20 gaps go to Phase 6 and 36 to Phase 7. Those 56 remain missing.
# Then 769 -> 756 with Phase 6 slice 1: thirteen native provenance value
# declarations. Block/message lifecycle and the five upstream native tests
# stay missing until integrated with AssistantContent.
# Then 756 -> 724 with Phase 6 slice 2: integrated native block/message
# lifecycle, StopReason/turn_failure, malformed ToolFunction arguments and ten
# original native/message tests.
# Then 724 -> 679 with Phase 6 slice 3: history adaptation and
# original history tests, target-aware WireIds, and error_result.
# Then 679 -> 669 with Phase 6 slice 4: the response history/stop doors
# and five original unknown-finish policy cells.
# Then 669 -> 668 with Phase 6 slice 5: legal_call_id for the OpenAI Chat adopter.
# Then 668 -> 667 with Phase 6 slice 7: Moonshot's unlisted-id image rule.
# Then 667 -> 666 with Phase 6 slice 16: the original shared Chat raw-tools test.
# Then 666 -> 665 with Phase 6 slice 17: Mira's pinned provider-name API.
# Then 665 -> 664 with Phase 6 slice 18: llama.cpp's pinned provider-name API.
# Then 664 -> 663 with Phase 6 slice 19: concrete unsigned-thinking triage into Phase 10.
# Then 663 -> 662 with Phase 6 slice 20: Hugging Face's pinned provider-name API.
# Then 662 -> 659 with Phase 6 slice 21: Responses normalization and stored continuations.
# Then 659 -> 658 with Phase 6 slice 22: xAI provider-name API.
# Then 658 -> 654 with Phase 6 slice 26: four exact ChatGPT Responses option cells.
# Then 654 -> 651 with Phase 6 slice 28: exact sparse/named stream-start cells.
# Then 651 -> 638 with Phase 6 slice 29: nine Responses history and four argument-stream cells.
# Then 638 -> 606 with Phase 6 slice 30: canonical citation vocabulary and exact citation cells.
# Then 606 -> 587 with Phase 6 slice 31: all Chat history/hard cells and the Ollama dialect.
# Then 587 -> 575 with Phase 6 slice 33: Messages native encoder/media and tool-input settings.
# Then 575 -> 549 with Phase 6 slice 34: indexed native Messages decode/citations/history.
# Then 549 -> 530 with Phase 6 slice 35: Gemini native target/encoding.
# Then 530 -> 510 with Phase 6 slice 36: Gemini native decoder/citations and numeric-gap triage.
# Then 510 -> 507 with Phase 6 feature 6A: malformed driver input and transcript feedback.
# Then 507 -> 453 with feature 6B.1: complete Cohere native/Compatibility adoption.
# Then 453 -> 417 with feature 6B.2: complete Ollama native/Compatibility Chat adoption.
# Then 417 -> 378 with feature 6B.3: complete Anthropic public Messages adoption.
# Then 378 -> 363 with Gemini public GenerateContent feature 6B.4.
# Then 363 -> 342 with Gemini native Interactions feature 6B.5.
# Then 342 -> 324 with feature 6D: structured output, transcript helpers and
# the history restatement matrix.
# Then 324 -> 317 with feature 7A: the stream/transcript contract, delivered
# and the websocket conformance cells.
# Then 317 -> 297 with feature 8A: the OpenAI family's auth/config/modality/
# route declarations triaged against their existing port.
# Then 297 -> 285 with feature 8B: the shared Chat fragment merge corpus and the
# shared finish vocabulary cells.
# Then 285 -> 280 with feature 8C: the Chat request-corpus cells on the native
# body builder.
# Then 280 -> 257 with feature 8D: the 12 Chat `reported` cells and the 11
# remaining Chat `tests.rs` cells.
# Then 257 -> 255 with feature 8F: the two Responses WebSocket cells the raw
# parser made portable.
# Then 255 -> 253 with feature 8G: the raw-capture and media-matrix cells.
# Then 253 -> 241 with feature 8H: the OpenAI body-check cells.
# Then 241 -> 235 with feature 8I: the OpenAI option-mapping cells.
# Then 235 -> 234 with feature 8J: Azure's dated-version refusals.
# Then 234 -> 232 with feature 8K: xAI's mapping cells.
# Then 232 -> 230 with feature 8M: the two native-auth record cells.
# Then 230 -> 226 with feature 8L: the dialect-table cells and the gateway refusal.
# Phase 9's numeric boundary closed three Gemini rows that carried a phase note
# rather than a triage marker, so the ceiling stood at 226.
# Then 226 -> 225 with Phase 9's media readers: the blocked-image-reply cell.
# Then 225 -> 181 with Phase 9's typed provider-option/streaming cells (9D/9E):
# the 44 rows the pin registered as untriaged now name their landed cells.
# Then 181 -> 157 with Phase 10's non-chat reconciliation (10A): the Cohere and
# Ollama embedding/model-listing declarations now name the wires and cells that
# carry them.
# Then 157 -> 150 with Phase 11's remaining surfaces (11B): OpenRouter's, Z.AI's
# and Moonshot's extension cells, and the provider-name constants of OpenRouter,
# Groq, Doubleword and Hyperbolic.
# Then 150 -> 144 with 11D: the OpenAI embedding reply usage rows, which name the
# shared `OpenAIUsage` and its normalization.
# Then 144 -> 139 with 12A: the error vocabulary's refused-option reader and the
# tool report round trip.
# Then 139 -> 128 with 12C: the `Lenient` reply vocabulary and the ten
# `json_utils/tests.rs` cells (the partial reads, the string-or-value field and
# the string-or-vector shapes), which now name the shared module and their cells.
# Then 128 -> 127 with 12D: the tool context's decode-source cell, which names
# `ToolContextError::Decode` and its `#source`.
# Then 127 -> 117 with Phase 13's vector-store surface: the two named result
# types, `SqlCondition`'s `range`/`between` and its two placeholder cells, the
# four payload-contract cells and the typestate builder, which now name the
# wire and cells that carry them.
# Then 117 -> 115 with 14A: the telemetry streaming rule ported
# `SpanBuilder#streaming` and the adopted-parent operation/stream-flag cell.
# Then 115 -> 114 with 14C: the written reply's origin-before-first-item cell.
# Then 114 -> 93 with 14D: the trace capture the equivalence matrix reads
# through (`spec/support/trace_capture.cr`), which the pin's test_utils named.
# Then 93 -> 0 with Phase 16 (2026-12-11): the full reconciliation — every row
# the v0.44 re-base left untriaged now names the cell that covers it, or the
# divergence it is (one Rust unwind-safety cell and five dev-only fixture rows).
private LEDGER_UNTRIAGED_LIMIT = 0

private LEDGER_TRIAGE_MARKERS = [
  "triage against spec/crig/**",
  "New key in v0.43",
]

private def ledger_untriaged_rows : Array(Array(String))
  path = File.join(__DIR__, "..", "..", "plans", "inventory", "rust_port_inventory.tsv")
  File.read(path).lines.compact_map do |line|
    next if line.starts_with?("#") || line.blank?
    next unless LEDGER_TRIAGE_MARKERS.any? { |marker| line.includes?(marker) }

    line.split('\t')
  end
end

describe "the parity ledger's triage markers" do
  it "does not come back, and marks only rows still waiting for triage" do
    rows = ledger_untriaged_rows

    # The drain is complete, so the ceiling is 0: a marker may not return. It can
    # only fall, so a re-base that surfaces new untriaged symbols has to say so
    # here in the same commit.
    rows.size.should eq(LEDGER_UNTRIAGED_LIMIT)
    # A marker is a claim that the row has no evidence yet, so it belongs only on
    # a `missing` row: re-pointing one without removing the marker would read as a
    # gap that is already closed.
    rows.each { |row| row[2].should eq("missing") }
  end
end

# The re-base demoted rows to `in_progress` when the old spec monolith split:
# each claimed a port whose cell no longer existed. They were re-pointed one
# family at a time — 375 → 0, closing with the file loader, the two providers'
# model constants and the two reasoning cells. The bucket is a second ratchet at
# a hard zero: a row either names the landed cell that covers it (`ported`) or
# the gap it stands for (`missing`, registered in the phase that owns it).
private def ledger_in_progress_rows : Array(Array(String))
  path = File.join(__DIR__, "..", "..", "plans", "inventory", "rust_port_inventory.tsv")
  File.read(path).lines.compact_map do |line|
    next if line.starts_with?("#") || line.blank?

    row = line.split('\t')
    next unless row[2]? == "in_progress"

    row
  end
end

describe "the parity ledger's in_progress bucket" do
  it "is empty and cannot come back" do
    ledger_in_progress_rows.should be_empty
  end
end
