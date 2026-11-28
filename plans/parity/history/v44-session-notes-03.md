# v0.44 session notes — part 3

**Status: archived snapshot (2026-11-28).** Historical figures and next steps
are preserved as recorded; resume only from [the live roadmap](../../parity.md).

- **Phase 4, slice 10** — DeepSeek's extension, the second extras-only one:
  `src/crig/providers/deepseek/extension.cr` — the marker
  (`Providers::DeepSeek::Extension`), `DeepSeekOptions` (no field: thinking and
  its effort are generation options, so nothing is written) and
  `DeepSeekExtras` (the two context-cache counters, the reasoning tokens and the
  backend fingerprint, read by pointer with `reply_text`/`reply_number`). The
  empty v0.43 `DeepSeekExt` and its `DeepSeekExtBuilder` (no upstream
  counterpart, no caller) are retired for the marker, and
  `Providers::DeepSeek::PROVIDER_NAME` is added — the marker keys its options by
  it, and the family's `ISSUER` now reads it instead of repeating the literal.
  Cells: `spec/crig/providers/deepseek/extension_spec.cr` (3 — the marker, the
  empty options leaving the wire's body byte-identical, and the extras read from
  the pinned `deepseek/portability_matrix/from_openai_responses` recording,
  which carries 256 / 247 / 25 and the fingerprint the upstream cell asserts).
  Two cells stay `missing` in **Phase 5**: the unary one reaches its extras
  through the response door (and asserts a foreign marker reads `None`), and the
  streamed one is already in the nine streamed-extras parity cells. 7 ledger
  rows drained, ceiling 1,191 → 1,184.
- **Phase 4, slice 11** — Perplexity's extension, the third extras-only one and
  the richest: `src/crig/providers/perplexity/extension.cr` — the marker
  (`Providers::Perplexity::Extension`), `PerplexityOptions` (no field: its Sonar
  Chat API was retired, so its request fields are left to `additional_params`)
  and `PerplexityExtras` (the cited URLs, the search results, the images, the
  follow-up questions, the per-request cost and the search-context size) with
  `SearchResult` and `PerplexityCost`. The empty v0.43 `PerplexityExt` is retired
  and `Providers::Perplexity::PROVIDER_NAME` added. Cells:
  `spec/crig/providers/perplexity/extension_spec.cr` (2 — the marker, and the
  recorded `perplexity/agent/completion_with_perplexity_options` reply, whose
  fifteen citations, fifteen results, five questions and `0.00508` cost are the
  values upstream's cell asserts). Both upstream cells stay `missing` in
  **Phase 5** (the response door, and the streamed parity list). 8 ledger rows
  drained, ceiling 1,184 → 1,176.
- **Phase 4, slice 12** — ChatGPT's extension, the first since Groq's whose cells
  are all whole: `src/crig/providers/chatgpt/extension.cr` — the marker
  (`Providers::ChatGPT::Extension`), `ChatGptOptions`/`ChatGptResponses` over the
  one `"openai.responses"` section the backend speaks (with `prompt_cache_key`,
  `client_metadata` and `access_programs`), and `ChatGptExtras`, the terminal
  response object's eight fields. It **reuses rather than restates**: the request
  side is the OpenAI extension's `AccessPrograms`/`CyberAccess`, and the reply
  side is its `Envelope` (with `ItemPhase`) — the view upstream keeps `pub(crate)`
  for exactly this provider, which the port's `Envelope` doc already anticipated.
  `Providers::ChatGPT::PROVIDER_NAME` lands here too: its ledger row claimed
  `ported` while citing `src/crig/providers` and a reconciliation note. Cells:
  `spec/crig/providers/chatgpt/extension_spec.cr` (3 — the marker, the fully set
  section writing no reserved leaf under the route its wire states, and the
  message phases with their nil cases). 10 ledger rows drained (8 declarations
  plus both cells), ceiling 1,176 → 1,166.
- **Phase 4, slice 13** — Copilot's extension, the fourth extras-only one:
  `src/crig/providers/copilot/extension.cr` — the marker
  (`Providers::Copilot::Extension`, keyed by the `copilot` dialect name its wires
  report; the provider-name constant stays a recorded divergence because this
  build routes with the literal), `CopilotOptions` (no field: its intent is a
  header the wire sets) and `CopilotExtras` with the billing object both routes
  carry (`CopilotUsage`/`TokenDetail`) and the Chat route's prompt filter
  verdicts. Cells: `spec/crig/providers/copilot/extension_spec.cr` (3 — the
  marker, and the two recorded replies, Chat and Responses, whose billing objects
  are the values upstream's cells assert: 38 input tokens at 0, and 73 at
  175 000 000 000 with `total_nano_aiu` 726 775 000). **All three upstream cells
  stay `missing`** in **Phase 5** — two read off the response door (one per
  route) and the third folds a recorded stream — with the reads pinned meanwhile.
  7 ledger rows drained, ceiling 1,166 → 1,159.
- **Phase 4, slice 14** — xAI's extension: `src/crig/providers/xai/extension.cr` —
  the marker (`Providers::XAI::Extension`, keyed by the `xai` dialect name),
  `XaiOptions`/`XaiShared` over the one shared section (`prompt_cache_key`, which
  routes requests sharing a prefix to the same cache, read by Chat and Responses
  alike) and `XaiExtras` (the cost in ticks of 10^-10 USD, the sources read, the
  server-side tool calls and their per-tool breakdown, read by pointer from
  `usage`). Cells: `spec/crig/providers/xai/extension_spec.cr` (6 — the marker, the
  key on each route with its wire's API, the reserved-leaf walk over three wires,
  and the two Responses recordings plus a built Chat reply). Three cells stay
  `missing` in **Phase 5** (two read off the response door, the third folds a
  hand-built stream) with their reads pinned meanwhile. One finding: the
  web-search recording states `num_sources_used: 0`, which upstream's cell does
  not assert — the read pins it. 10 ledger rows drained, ceiling 1,159 → 1,149.
- **Phase 4, slice 15** — Together AI's extension:
  `src/crig/providers/together/extension.cr` — the marker
  (`Providers::Together::Extension`, keyed by the `together` dialect name),
  `TogetherOptions`/`TogetherShared` over the one shared section of five
  top-level options (`chat_template_kwargs`, `top_k`, `min_p`,
  `repetition_penalty`, `safety_model`), and `TogetherExtras` (the reply's
  warnings and the first choice's reasoning). `Providers::Together::PROVIDER_NAME`
  lands with it. Cells: `spec/crig/providers/together/extension_spec.cr` (8 — the
  marker, each option at the top level, the reserved-leaf walk, and a built
  reply's extras, since no Together recording exists). One cell stays `missing` in
  **Phase 5** (it reads off the response door) with its read pinned meanwhile.
  18 ledger rows drained, ceiling 1,149 → 1,131.
- **Phase 4, slice 16** — Moonshot's extension:
  `src/crig/providers/moonshot/extension.cr` — the marker
  (`Providers::Moonshot::Extension`, keyed by the `moonshot` dialect name both of
  its wires report), `MoonshotOptions`/`MoonshotChat`/`MoonshotThinking` over the
  one `"openai.chat"` section (so its Anthropic-format Messages route reads none
  of it), `ThinkingKeep`, and `MoonshotExtras` — the choice usage and prompt
  token details on the OpenAI-format route, the stop fields on the Messages route
  through the shared `Anthropic::MessagesStop`. The empty v0.43 `MoonshotExt` is
  retired and `Providers::Moonshot::PROVIDER_NAME` added. Cells:
  `spec/crig/providers/moonshot/extension_spec.cr` (8 — the marker, the `keep`
  merge with a synthesized `thinking.type`, the key, the reserved-leaf walk, the
  Messages route reading nothing, both routes' reads and the field-setter law).
  Three cells are registered: `thinking_keep_joins_the_mapped_thinking` in
  **Phase 11** (its merge half ported) and the two extras ones in **Phase 5**.
  16 ledger rows drained, ceiling 1,131 → 1,115.
- **Phase 4, slice 17** — Azure OpenAI's extension:
  `src/crig/providers/azure/extension.cr` — the marker
  (`Providers::Azure::Extension`), `AzureOptions`/`AzureChat` over the one
  `"openai.chat"` section, and `AzureExtras`. It **reuses rather than restates**:
  the request side is `OpenAI::ChatOptions` (upstream's flatten) plus Azure's own
  `data_sources`, and the reply side is `OpenAI::PromptTokensDetails`/
  `CompletionTokensDetails` beside Azure's content-filter verdicts.
  `Providers::Azure::PROVIDER_NAME` (`azure.openai`, the name its wire reports and
  the catalog's vendor) lands with it. Cells:
  `spec/crig/providers/azure/extension_spec.cr` (6 — the marker, the data sources,
  OpenAI's fields on Azure, the reserved-leaf walk over two API versions, a
  content-filtered reply read through Copilot's recording — the one upstream
  reads too, since no Azure recording exists — and the field-setter law). One cell
  stays `missing` in **Phase 5** (the response door) with its read pinned. 19
  ledger rows drained, ceiling 1,115 → 1,096.
- **Phase 4, slice 18** — MiniMax's extension:
  `src/crig/providers/minimax/extension.cr` — the marker
  (`Providers::MiniMax::Extension`, keyed by the `minimax` dialect name both of
  its wires report), `MiniMaxOptions` with a section per route
  (`MiniMaxChat.reasoning_split` on `"openai.chat"`, `MiniMaxMessages.metadata_user_id`
  on `"anthropic.messages"`, nested under `metadata` as upstream's `Nested`
  writes it), and `MiniMaxExtras` — the split reasoning and MiniMax's status
  envelope on the OpenAI-format route, the stop fields on the Messages route
  through the shared `Anthropic::MessagesStop`. `Providers::MiniMax::PROVIDER_NAME`
  lands with it. Cells: `spec/crig/providers/minimax/extension_spec.cr` (7 — the
  marker, each route's option, the reserved-leaf walk over three Chat wires, both
  routes' reads, and the field-setter law including the written `false`). Two
  cells stay `missing` in **Phase 5** with their reads pinned. 18 ledger rows
  drained, ceiling 1,096 → 1,078.
- **Phase 4, slice 19** — Z.AI's extension:
  `src/crig/providers/zai/extension.cr` — the marker
  (`Providers::ZAI::Extension`, keyed by the `zai` provider name both of its wires
  report), `ZaiOptions` over the one `"openai.chat"` section (which its
  Anthropic-format Messages route never reads, so that route sends nothing),
  `ZaiChat` (`do_sample`, `request_id`, `user_id`, and `thinking` holding
  `clear_thinking`), `ZaiThinking` (which states `#empty?` so an unset object stays
  out of the body, as upstream's `is_empty` skip does) and `ZaiExtras` — the
  request id on the OpenAI-format route, the two stop fields on the Messages route
  through the shared `Anthropic::MessagesStop`. `Providers::ZAI::PROVIDER_NAME`
  (`zai`) lands with it. Cells: `spec/crig/providers/zai/extension_spec.cr` (9 —
  the marker with both wires' APIs pinned together, the three top-level options,
  the nested `clear_thinking` and its omitted empty object, the reserved-leaf walk
  over two Chat wires, both routes' reads, and the field-setter law with the
  written `false`). Three cells stay `missing`: two in **Phase 5** (they read off
  the response door) and `clear_thinking_joins_the_mapped_thinking` in **Phase 8**
  — the `thinking` type it joins is what that route's wire maps from `Reasoning`,
  so the cell is registered rather than weakened. Its reads are pinned here
  meanwhile. 19 ledger rows drained, ceiling 1,078 → 1,059. The sweep found no
  second implementation to replace: the port's only Z.AI-side stand-ins are the
  empty v0.43 `ZAiExt`/`ZAiAnthropicExt` structs, which this slice leaves in place
  (the plan measured Z.AI as retiring nothing) and which the marker does not
  shadow.
- **Phase 4, slice 20** — Mistral's extension:
  `src/crig/providers/mistral/extension.cr` — the marker
  (`Providers::Mistral::Extension`, keyed by `Providers::Mistral::PROVIDER_NAME`),
  `MistralOptions`/`MistralShared` over the one shared `*` section
  (`prompt_mode` — one-member `PromptMode` spelling `"reasoning"` —,
  `safe_prompt`, `prompt_cache_key`, `frequency_penalty`, `presence_penalty`
  and `prediction`), and `MistralExtras` with `MistralPromptTokens`: the
  service tier, the prompt's audio seconds, the older `num_cached_tokens`
  counter and the token details, read from the shared `usage` object of any
  route's reply (upstream's `_api` ignores the route, and so does the read).
  Two findings: `prediction` **reuses OpenAI's `Prediction`**, which the
  OpenAI extension already carried, rather than restating its one-variant
  tagged shape; and the dead v0.43 `MistralExt` (`mistral/client.cr`) is
  **retired** for the marker. Cells:
  `spec/crig/providers/mistral/extension_spec.cr` (10 — the marker, all six
  options, the reserved-leaf walk over two Chat wires, the written-`false`
  law, and the extras read from the recording the upstream cell reads:
  `mistral/multimodal_content/blocking_raw_model_sends_audio`, whose tier is
  `standard`, prompt audio 5 seconds and details 375 / 9 tokens). Two cells
  stay `missing` in **Phase 5** — the unary one reads off the response door and
  the streamed one needs this phase's one `raw` — with the unary read pinned
  in that spec. 22 ledger rows drained, ceiling 1,059 → 1,037.
