# v0.44 session notes — part 2

**Status: archived snapshot (2026-11-28).** Historical figures and next steps
are preserved as recorded; resume only from [the live roadmap](../../parity.md).

- **Phase 4, slice 2** — Guarantee 3's mechanism:
  `spec/crig/completion/extras_off_decode_path_spec.cr` walks every provider
  source file, exempts only `extension.cr`/`extension/` paths, and fails on
  `ExtensionOptions`, `ReplyExtras`, `ProviderExtension`, a qualified
  `::Extension` or a `module Extension` declared elsewhere — so no encoder or
  decoder can read a typed view. Checked red by adding a real violation and
  reverting it; Gemini's cache-extension `struct Extension` is deliberately not
  matched.
- **Phase 4, slice 3** — Groq's provider extension, the first real one:
  `src/crig/providers/groq/extension.cr` holds the marker
  (`Providers::Groq::Extension`: `PROVIDER`, `Options`, `Extras`), `GroqOptions`
  over one shared section (`reasoning_format`/`include_reasoning` mutually
  exclusive, `search_settings`, `citation_options`), `SearchSettings`,
  `CitationOptions` and `GroqExtras`; it reuses the provider's existing
  `Groq::ReasoningFormat` instead of adding a second enum. Cells:
  `spec/crig/providers/groq/extension_spec.cr` (the options as the body the merge
  writes through Groq's real wire, the exclusivity both ways, "no leaf the request
  or a mapped option owns", and the extras from a recorded reply including the
  sparse, empty-list and wrong-shape cases), plus the conformance walk in
  `provider_extension_spec.cr` reading the marker's three names. Two real findings:
  a `false` option value is set and must be written (the merge cell caught it),
  and `reply_field` did not index arrays, so `/choices/0/...` read as absent —
  JSON pointers index arrays now. Twenty-four ledger rows drained,
  ceiling 1,611 → 1,587.
- **Phase 4, slice 4** — llama.cpp's provider extension:
  `src/crig/providers/llamacpp/extension.cr` — the marker, `LlamaCppOptions`
  over a shared section of eleven fields (chat-template arguments,
  `reasoning_format` in kebab case, `n_probs`, `samplers`, `top_k`, `min_p`,
  `typical_p`, the three Mirostat fields, `id_slot`, `timings_per_token`) and
  `LlamaCppExtras` with `Timings` (nine counts and durations). Cells:
  `spec/crig/providers/llamacpp/extension_spec.cr` — every option through the
  provider's own wire, every reasoning word, unset left out and `false` written,
  and the timings read from a recorded reply. The walk carries both extensions
  now. Thirty-four ledger rows drained, ceiling 1,587 → 1,553.
- **Phase 4, slice 5** — OpenAI's provider extension, the largest:
  `src/crig/providers/openai/extension/{chat,responses}.cr` plus
  `extension.cr` — the Chat section (`ChatOptions`, `Prediction`, `Modality`,
  `AudioOutput`/`AudioFormat`, `WebSearchOptions`/`SearchContextSize`/
  `UserLocation`/`ApproximateLocation`, `PromptTokensDetails`/
  `CompletionTokensDetails`), the Responses section (`OpenAiResponsesOptions`,
  `ReasoningOptions`, `ContextManagement`, `PromptCacheOptions`,
  `AccessPrograms`, `CyberAccess`, `ItemPhase`), `Envelope`, and the marker with
  `OpenAiOptions`/`OpenAiShared`/`OpenAiExtras` over both routes and the shared
  section. The Chat wire now states `openai.chat` and the Responses wire
  `openai.responses`, which is what keys the sections. Cells:
  `spec/crig/providers/openai/extension_spec.cr` (21, each section's fields
  through the merge, the Chat section skipped on Responses with no warning, raw
  `additional_params` above a typed option, the reserved-leaf walk over three
  Chat wires, the extras from a recorded reply and from built Responses
  documents, and the field setter/section form equality) plus
  `spec/support/provider_extensions.cr`, the harness the remaining extensions
  reuse (upstream `test_utils/provider_extensions`). Four findings: the port
  already held five of these enums for the Responses wire, so they were
  **widened in place** (`Include` +3 members and the corrected
  `computer_call_output.output.image_url` reader spelling, `ReasoningMode` +
  `standard`, and `ReasoningContext`/`ReasoningSummaryLevel`/
  `TruncationStrategy` reused by name); `prediction: <struct>` and
  `UserLocation` are structs where upstream's single-variant tagged enums are,
  writing the same objects; and **a `false` option is set and must be written** —
  `store(false)` vanished from the shared section until the cell caught it
  (`logprobs(false)`/`background(false)` had the same shape); and **the route name
  cannot live on the marker** — a wire naming `Extension::API_CHAT` trips
  Guarantee 3's guard and a `NAME = "value"` constant for it trips Guarantee 4's
  walk, so both sides spell `"openai.chat"`/`"openai.responses"` where upstream
  does, and a cell asserts they agree. 100 ledger rows
  drained, ceiling 1,553 → 1,453; the two that stay are registered (the
  model-fact body check with OpenAI's `options.rs`, in this phase; the
  streamed-extras parity in Phase 5).
- **Phase 4, slice 6** — OpenRouter's provider extension:
  `src/crig/providers/openrouter/extension.cr` — the marker, the one shared
  section (`OpenRouterOptions`/`OpenRouterShared`: `provider`, `models`,
  `plugins`, `session_id`, `metadata`, `reasoning`, `top_k`, `min_p`, `top_a`,
  `repetition_penalty`, `user`), `ModelFallbacks` + `EmptyFallbacks`,
  `ReasoningExtra`/`ReasoningSummary` and `OpenRouterExtras` over both routes.
  Cells: `spec/crig/providers/openrouter/extension_spec.cr` (22 — the routing
  preferences as one `provider` object, every sampling knob, both routes reading
  the same entry, the reserved-leaf walk over two Chat wires, the fallback list
  beside the request's own model and its override, the empty-list refusal, raw
  `additional_params` above typed fallbacks, the streaming encode, and the extras
  from the recorded Chat and Responses replies). Three findings: **thirty-seven
  of its 85 rows were already ported** — the port carried the routing vocabulary
  (`ProviderPreferences`, `ProviderSort`, `ProviderSortConfig`, the thresholds,
  `MaxPrice`, `DataCollection`, `Quantization`, `SortPartition`) for this
  provider's request side, so the extension reuses it and the rows point at
  `provider_preferences_spec.cr`'s 40 cells; the extension's own name was
  **occupied by dead surface** (empty `OpenRouterExt`/`OpenRouterExtBuilder`
  structs with no upstream counterpart and no caller — retired here); and
  `EmptyFallbacks` is raised by the constructor where upstream returns
  `Err(EmptyFallbacks)`, the recorded fallible-builder divergence. 83 ledger rows
  drained, ceiling 1,453 → 1,370; two stay registered (the streamed-extras parity
  in Phase 5, `reasoning_exclude_joins_the_mapped_effort` in Phase 11).
- **Phase 4, slice 7** — Anthropic's provider extension, the measured slice:
  `src/crig/providers/anthropic/extension.cr` holds the marker
  (`Providers::Anthropic::Extension`: `PROVIDER`, `Options`, `Extras`, the seven
  `*_BETA` flags and the three-model `FAST_MODELS` list),
  `AnthropicOptions`/`AnthropicShared` over the one shared `*` section (the ten
  fields, each nested as the API spells it), the five enums (`InferenceGeo`,
  `Speed`, `SkillKind`, and `Fallbacks`/`ContainerParam` as kinds over their
  payloads, which is how the port states upstream's tagged and untagged enums),
  `TaskBudget`, `Skill`, `ContextManagement`, `McpServer`, `StopDetails`,
  `ServerToolUse`, `Container`, `AnthropicExtras` and `MessagesStop` (the
  `pub(crate)` stop-field reader Z.AI's and Minimax's extras will reuse). The two
  model-fact refusals come from the typed options' `#unsupported`
  (`"anthropic.*.top_k"` on a model whose catalog entry says `sampling: never`,
  `"anthropic.*.speed"` for fast mode on a model outside the three), so no
  `map_options` was needed. Cells:
  `spec/crig/providers/anthropic/extension_spec.cr` (19 — every option as the body
  the merge writes, both refusals plus the `OnUnsupported::Ignore` and
  request-model cases, `additional_params` above the typed layer, the
  reserved-leaf walk beside the wire's own encoder, a gateway reading its own
  entry, the extras from built replies including sparse and wrong-shape documents,
  and `claude_spec`'s one spelling rule). Five findings: the dead v0.43
  `AnthropicExt` retired for the marker (as OpenRouter's was); **`CacheCreation`
  reused** — the extras read the usage decode's `Usage::CacheCreation`, whose two
  fields now default to `0` as upstream's `serde(default)` does, which is what
  lets a sparse `usage.cache_creation` read; **`claude_spec` moved out of Phase 10**
  because the refusal hook reads it, and its row and a cell moved with it; the
  `_BETA` classifier had to be narrower than the plan said (`_BETA$` alone eats
  Together's `ZEPHYR_7B_BETA`, a real model id, so Guarantee 4's walk now requires
  the dated flag value too); and the route name is spelled on both sides
  (`"anthropic.messages"` in the extras' guard and in the Messages wire's
  `Descriptor#api`) with a cell pinning them, OpenAI's precedent — a constant would
  trip Guarantee 4's walk. The conformance walk now carries the API each marker's
  extras read, because Anthropic's refuse another route's document. 57 ledger rows
  drained, ceiling 1,370 → 1,313; three stay registered (the history container and
  the mapped-effort merge in Phase 10, the `ReplyExtras` door in Phase 5), and each
  portable half was ported under its own name.
- **Phase 4, slice 8** — Gemini's provider extension:
  `src/crig/providers/gemini/extension.cr` holds the marker
  (`Providers::Gemini::Extension`), one `GeminiOptions` over three sections
  (`"*"`, `"gemini.generate_content"`, `"gemini.interactions"`) whose
  `generationConfig` setters write the GenerateContent section's entries and
  whose section setters replace it, `GeminiShared`, `GenerateContentOptions`,
  `GeminiGenerationConfig`, the provider-side `GenerationConfig`/`ThinkingConfig`,
  `CandidateCount`, `MediaResolution`, the speech family, `InteractionsOptions`/
  `InteractionsGenerationConfig`, and `GeminiExtras` with the raw reply views
  (rating/feedback/modality counts, the grounding and URL-context families). The
  sweep paid again: **eleven declarations were re-pointed, not rewritten** — the
  family already carried `SafetySetting`, `ResponseModality`, `ImageConfig`,
  `CitationMetadata`/`CitationSource`, `LogprobsResult`/`TopCandidate`/
  `LogProbCandidate`, and `Interactions::AgentConfig`/`ThinkingSummaries`/
  `SpeechConfig`/`InteractionStatus`. Cells:
  `spec/crig/providers/gemini/extension_spec.cr` (32 — every option as the body
  the merge writes on the route that reads it, each route's section kept off the
  other, the raw layer above the typed entries, the reserved-leaf walk over both
  wires, both routes' reply views, and the two field-setter laws). Four findings:
  `HarmCategory` gained the request-only `HarmCategoryJailbreak` kind (its reply
  parse accepts `HARM_CATEGORY_JAILBREAK`) and, with `HarmBlockThreshold`, the
  `#to_interactions_wire` spelling the second route needs; `HarmBlockThreshold`
  had **no `to_wire` at all** (a plain Crystal enum serializes as
  `block_only_high`, so the reused `SafetySetting` wrote the wrong word) and
  gained the `BLOCK_ONLY_HIGH` spelling; `ImageConfig` and
  `Interactions::SpeechConfig` gained the builders upstream's types state; and
  every raw reply view states its `JSON::Field` camelCase key, because Crystal
  would write `token_count` (the cell reading `promptFeedback.blockReason` is
  what caught it). Both wires now state their API (`gemini.generate_content` /
  `gemini.interactions`), which is what keys the sections. 116 ledger rows
  drained, ceiling 1,313 → 1,197; **six cells stay registered** (all Phase 9's
  wire: the mapped `Reasoning` budget, the request's `temperature` in
  `generationConfig`, the body's `safetySettings: null`, `agent` replacing
  `model`, `continues_stored`, and the resume wire's refusal), each with its
  portable half ported under its own name.
- **Phase 4, slice 9** — Xiaomi MiMo's extension, the smallest:
  `src/crig/providers/xiaomimimo/extension.cr` — the marker
  (`Providers::XiaomiMimo::Extension`), `XiaomiMimoOptions` (no field, so
  `#sections` is empty and the request carries no entry — MiMo has no typed
  request option, its web search being a server tool in
  `additional_params.tools`), and `XiaomiMimoExtras`
  (`annotations` on the OpenAI-format route, the two stop fields on the Messages
  route read through the `Anthropic::MessagesStop` reader upstream reuses here,
  and an empty view — not an error — for any other API). Two findings: both of
  its cells read their extras off a response's `ReplyExtras` door, so both stay
  `missing` in **Phase 5** with the reads pinned by
  `spec/crig/providers/xiaomimimo/extension_spec.cr` meanwhile; and the empty
  v0.43 `XiaomiMimoExt`/`XiaomiMimoAnthropicExt` structs were retired for the
  marker (`XiaomiMimoAnthropicBuilder` stays — it is real config), with
  `Providers::XiaomiMimo::PROVIDER_NAME` added because both wires report it and
  the marker keys its options by it. 6 ledger rows drained, ceiling
  1,197 → 1,191.
