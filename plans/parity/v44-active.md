# v0.44.0 Parity Plan — phase status roll-up (IN PROGRESS)

> **Status: in progress (opened 2026-11-23).** Split out of
> [`plans/parity.md`](../parity.md), which keeps the **Where we are** block
> (last landed, current focus, next up, porting gotchas, gate baseline) and the
> plan-file index. The per-item checklist is [`plans/v44.md`](../v44.md); the
> delta record is [`plans/v44_phase_0_triage.md`](../v44_phase_0_triage.md)
> with its 369-row inventory
> [`plans/inventory/v44_delta_triage.tsv`](../inventory/v44_delta_triage.tsv).

**Upstream release:** `v0.44.0`
(`2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`, tagged 2026-10-07).
**Previous baseline:** `v0.43.0`
(`654567eb64274fca00cab86cdd32c86b9913769e`) — ported, released as `0.43.0`,
closed; do not re-open.

**Opened with:** the vendor re-pinned to v0.44.0, Phase 0's delta recorded — the
path triage (369 `rig-core` paths: 119 added, 221 modified, 27 deleted, 2
renamed, across 69 commits), its per-declaration twin (`v44_delta_symbols.tsv`,
6,097 rows) — and **the ledger re-based onto the new pin on 2026-11-23**:
**4,066 rows — 2,811 `ported`, 177 `intentional_divergence`, 1,078 `missing`**
(2,319 carried untouched, 9 moved, 1,754 v0.43 ids gone from the tree), with the
generated manifests at 2,688 API items and 1,378 tests. `make inventory` is green
and the marker ceiling in `spec/crig/ledger_triage_spec.cr` moved 0 → 1,738 (**937**
after Phases 1–4's slices) in the same commit. The
Crystal-side gates (`make format`, `make lint`, `make test`) are unaffected by
the pin, which changed only `vendor/rig`, the inventories and the docs.

**Ordering rule (the one thing that cannot slip):** TYPED_OPTIONS' `P1…P6` stack
is cumulative and is Phases 1–6 below. A provider wire ported before its stack
phase has encoded options — or a history entry, or a streamed `raw` — against a
shape that later changes, so it has to be ported twice. Land Phases 1–6 before
Phases 7–14.

## Phase status

| Phase | Focus | Status |
| --- | --- | --- |
| 0 | Delta triage, ledger re-base, regression corpus | **in progress** — the path delta (369 rows), the per-declaration drift (6,097 rows), the **ledger re-base** (4,066 rows: 2,336 ported / 177 divergences / 1,553 missing at the re-base; 2,999 / 178 / 889 today, ceiling recorded), the manifest regeneration, the **deletion triage** (all 20 deleted suites are fixture moves by #2713/#2720) and the `crystal_refs` re-points have landed; what remains is the fixture extraction (each fixture is owned by the phase that needs it) and the surviving-corpus re-read |
| 1 | Make room: `Usage.cost`, constructors, non-exhaustive enums | **landed** (six slices) — `Crig::Completion::Cost` + `Usage#cost` (`spec/crig/completion/cost_spec.cr`), the vector-search surface (#2683), the media constructors (#2685), **`ToolName` (#2689)** (`src/crig/completion/tool_name.cr`, carried by `ToolDefinition#name`), the **`#[non_exhaustive]` guard (#2735)** (`non_exhaustive_guard_spec.cr` walks every marked enum; Crystal forbids an `else` on an exhaustive case, so the compiler is the guard) and the **streamed vocabulary's own read-back (#2723)** (`StreamEvent`/`Part`/`Item` decode, the private mirror deleted). Two items left it by registration: the catalog-priced cache path → **Phase 3**, the agent half of #2723 (`MultiTurnStreamItem`) → **Phase 7** |
| 2 | Typed generation options on every completion wire | **landed** (eight slices) — `Crig::Completion::Options::{GenerationOptions, Reasoning, Effort, CacheRetention, ServiceTier, Verbosity, OnUnsupported, UnsupportedOption}` with `ProviderError.unsupported_option`/`EncodeError.unsupported` as its carrier; `OptionFields`/`Mapping`/`OptionMap` + `#fields`; the **`map_options` door** (`Options::Mapper`, an abstract def included by all nine completion wires, with a compile-time walk); `CompletionRequest#options` (on the wire only when not default); the **one merge** (`FinalBody.request_params` over `BaseInput`/`RawAt`, precedence base → options → `additional_params`); the **pre-encode check** (`Wire::Operation#prepare` + `Merge.check`); the **`option_matrix` golden** (nine wires × eight options, all `Refuse` until a provider phase maps them); and §12.1's **Anthropic automatic-caching deletion** (with a retirement spec). Two knob deletions stay open, each going with its wire's `cache` mapping: Chat `prompt_caching`/OpenRouter's caching rewrite → **Phase 11**, Anthropic's `top_level_cache_control` → **Phase 10** |
| 3 | Model catalog and connect-by-reference | **complete** — two slices landed 2026-11-24. Slice 1: `ProviderId`'s **catalog variant** (`Kind::{Registered,CatalogOnly}` over `CatalogOnly::ALL`, `ProviderId.catalog`, `#registered?`, `#served_by`, nilable `format`/`config`/`api_key_env`, `ProviderRef.registered`'s refusal). Slice 2: **the catalog itself** — `src/crig/catalog/` (`Catalog`, `Row`, `ModelSpec`, `Pricing` + its `cost`, `ReasoningSupport`, `CacheSupport`, `Modalities`, `Sampling`, `Compat`, `CatalogError`) with `models.json` copied byte for byte from the pin (1,422 rows over 26 vendors) and four specs under `spec/crig/catalog/`; 33 ledger rows drained, ceiling 1,687 → 1,654. Then slice 3 (`ModelSpec#validate` + the two `refusal` doors, and Guarantee 4's walk over every public model constant: 450 walked / 309 resolved / 141 registered) and slice 4's connect-by-reference (`ModelSelector`/`ConnectError`/`Registry.connect` and `ProviderConfig#base_url`); #2691's `rig-core` half (`AnthropicConfig.with_key`), its verify-rejection cell, the model-listing warning and the catalog-priced cost path (`Operation::Priced`) are in — the phase is complete |
| 4 | Typed provider options and reply extras | **in progress** — twenty-three slices landed 2026-11-24. Slice 1: the `ProviderOptions`/`ExtensionOptions`/`OptionsError` vocabulary, `Descriptor#api`, and the provider layer in `Merge.check`/`FinalBody.request_params`/`Merge.param` (16 rows). Slice 2: the `extras-off-decode-path` guard (Guarantee 3). Slices 3–5: three real extensions with the conformance walk — Groq's (24 rows), llama.cpp's (34) and **OpenAI's** (100, the largest: the Chat and Responses sections, `OpenAiOptions`/`OpenAiShared`/`OpenAiExtras`/`Envelope`, the two route API names on its wires, and `spec/support/provider_extensions.cr`, the reusable body/recorded-reply/reserved-leaf harness). Slice 6: **OpenRouter's** (83 rows — one shared section serving both routes, `ModelFallbacks`/`EmptyFallbacks`, `ReasoningExtra`, `OpenRouterExtras`, and 37 rows pointed at the routing vocabulary the port already had in `src/crig/providers/openrouter/completion.cr`; the dead `OpenRouterExt`/`OpenRouterExtBuilder` structs retired for the name). Slice 7: **Anthropic's** (57 rows — the marker, `AnthropicOptions`/`AnthropicShared` over its one shared section, the five enums, nine more types, the seven `*_BETA` flags, the `pub(crate)` `MessagesStop` reader, `claude_spec` moved out of Phase 10 because the refusal hook reads it, the dead `AnthropicExt` retired for the name, and 19 cells; three cells registered instead of claimed — the history container and the mapped-effort merge in Phase 10, the `ReplyExtras` door in Phase 5). Ceiling 1,627 → 1,313. Slice 8: **Gemini's** (116 rows — one `GeminiOptions` over three sections, the provider-side `GenerationConfig`/`ThinkingConfig` and the raw reply views, with **eleven declarations re-pointed at the family's existing vocabulary** (`SafetySetting`, `ResponseModality`, `ImageConfig`, `CitationMetadata`/`CitationSource`, `LogprobsResult`'s candidate types and `Interactions::AgentConfig`/`ThinkingSummaries`/`SpeechConfig`/`InteractionStatus`; `HarmCategory` gained the request-only jailbreak kind and both enums the snake-case spelling, `HarmBlockThreshold` its `BLOCK_ONLY_HIGH` `to_wire`, and `ImageConfig`/`Interactions::SpeechConfig` their builders) and 32 cells; six cells registered instead of claimed, all in Phase 9 — the mapped `Reasoning` budget, the request's `temperature` in `generationConfig`, the body's `safetySettings: null`, `agent` replacing `model`, `continues_stored`, and the resume wire's refusal). Ceiling 1,313 → 1,197. Slice 9: **Xiaomi MiMo's** (6 rows — no typed request option, so the options write nothing; the extras read `annotations` on the OpenAI-format route and the stop fields on the Messages route through the `Anthropic::MessagesStop` reader upstream reuses, with the empty v0.43 `XiaomiMimoExt`/`XiaomiMimoAnthropicExt` retired and `PROVIDER_NAME` added; both cells registered in Phase 5 because they read off the response door). Ceiling 1,197 → 1,191. Slice 10: **DeepSeek's** (7 rows — extras only like MiMo's: its options write nothing, and `DeepSeekExtras` reads the two cache counters, the reasoning tokens and the fingerprint; the dead `DeepSeekExt`/`DeepSeekExtBuilder` retired, `PROVIDER_NAME` added and read by `ISSUER`, and its options cell ported while both remaining cells go to Phase 5). Ceiling 1,191 → 1,184. Slice 11: **Perplexity's** (8 rows — extras only and the richest: citations, `SearchResult`, images, follow-ups, `PerplexityCost` and the search-context size; the retired Sonar Chat API leaves it no request field, the dead `PerplexityExt` retired for the marker, `PROVIDER_NAME` added, and its read pinned against the recorded reply while both cells go to Phase 5). Ceiling 1,184 → 1,176. Slice 12: **ChatGPT's** (10 rows — one `openai.responses` section under the API its wire already states, reusing the OpenAI extension's `AccessPrograms`/`CyberAccess` and its `Envelope`/`ItemPhase` for the reply, which upstream keeps `pub(crate)` for exactly this provider; `PROVIDER_NAME` landed here too, and **both cells are whole** — this is the first extension since Groq's to drain all of its own). Ceiling 1,176 → 1,166. Slice 13: **Copilot's** (7 rows — extras only: its intent is a header, so its options write nothing and the extras carry the billing object both routes use (`CopilotUsage`/`TokenDetail`) plus the Chat route's prompt filter verdicts; all three cells go to Phase 5, two through the response door and one through a recorded stream, with their reads pinned against the same recordings). Ceiling 1,166 → 1,159. Slice 14: **xAI's** (10 rows — one shared `prompt_cache_key` both routes read, and the extras its `usage` reports: cost in 10^-10 USD ticks, sources read, server-side tool calls and their per-tool breakdown; both routes' option cells and the reserved-leaf walk over three wires are ported, the three extras cells go to Phase 5 with their reads pinned against the two Responses recordings and a built Chat reply). Ceiling 1,159 → 1,149. Slice 15: **Together AI's** (18 rows — one shared section of five top-level options (`chat_template_kwargs`, `top_k`, `min_p`, `repetition_penalty`, `safety_model`) and the reply's warnings and reasoning; `PROVIDER_NAME` landed with it, and six of its seven cells are whole). Ceiling 1,149 → 1,131. Slice 16: **Moonshot's** (16 rows — one `openai.chat` section its Messages route never reads (`thinking_keep` beside the mapped thinking type, `prompt_cache_key`), and extras that read either route, the Messages one through the shared `Anthropic::MessagesStop`; the dead `MoonshotExt` retired and `PROVIDER_NAME` added; three cells registered — the mapped-thinking one in Phase 11 with its merge half ported, the two extras ones in Phase 5). Ceiling 1,131 → 1,115. Slice 17: **Azure OpenAI's** (19 rows — one `openai.chat` section of **OpenAI's `ChatOptions` reused** plus Azure's own `data_sources`, and extras that read OpenAI's two token-detail views beside Azure's content-filter verdicts; `PROVIDER_NAME` (`azure.openai`) added, and four of its five cells whole, the last read pinned against Copilot's recording). Ceiling 1,115 → 1,096. Slice 18: **MiniMax's** (18 rows — one entry with a section per route (`reasoning_split` on `openai.chat`, the end-user id on `anthropic.messages`) and extras that read either route, the Messages one through the shared `Anthropic::MessagesStop`; `PROVIDER_NAME` added, and four of its six cells whole). Ceiling 1,096 → 1,078. Slice 19: **Z.AI's** (19 rows — one `openai.chat` section (`do_sample`, `request_id`, `user_id`, `clear_thinking` under `thinking`) its Anthropic-format Messages route never reads, extras that read either route, and `PROVIDER_NAME` (`zai`) added; five of its eight cells whole, two registered in Phase 5 and the mapped-`thinking` one in Phase 8 with their reads pinned). Ceiling 1,078 → 1,059. Slice 20: **Mistral's** (22 rows — one shared `*` section (`prompt_mode`, `safe_prompt`, `prompt_cache_key`, both penalties and `prediction`, reusing OpenAI's `Prediction` shape) plus the extras Mistral adds to `usage` (`service_tier`, `prompt_audio_seconds`, `num_cached_tokens`, `MistralPromptTokens`); `PROVIDER_NAME` added, the dead `MistralExt` retired, and seven of its nine cells whole, the two Phase 5 ones pinned against the recording upstream reads). Ceiling 1,059 → 1,037. Slice 21: **Cohere's** (27 rows — the shared `*` penalties and the native `cohere.chat` section (`citation_options.mode`, `safety_mode`, `priority`, `k`, `logprobs`), with `CitationMode`/`SafetyMode` and `CohereExtras`; `PROVIDER_NAME` added, the chat wire states `api("cohere.chat")`, and eight of its eleven cells whole — three registered in Phase 10 because each needs the Compatibility API route this build lacks). Two findings: the extras' `BilledUnits`/`Tokens`/`Logprob` are stated **inside `module Extension`**, as upstream scopes them, because the family-level `Cohere::BilledUnits` is already defined twice (the embedding reply's and the legacy chat reply's) — registered in Phase 10; and the conformance walk carries `cohere` in an explicit native-only list, because `Catalog.builtin` drops the vendor's section until Phase 11 registers the selection. Ceiling 1,037 → 1,010. Slice 22: **Venice's** (36 rows — one shared `*` section (`venice_parameters` as the block its nine parameter setters forward into, plus a top-level `prompt_cache_key`) and extras reading the echoed block and the cost; `PROVIDER_NAME` added, and **nine declaration rows re-pointed at the vocabulary the family already carried** (`WebSearchMode`, `VeniceParameters` and its setters), with the echo/citation/cost types re-pointed the same way and `Cost`'s reader widened to accept a whole number; twelve of its fourteen cells whole, the other two Phase 5's response door and streamed parity). Ceiling 1,010 → 974. Slice 23, the last extension: **Ollama's** (37 rows — the shared `keep_alive` (a kind over a duration string or seconds) and the native `ollama.chat` section (the nested `options` object of eight model parameters plus `logprobs`/`top_logprobs`), with extras reading the daemon's record fields; its `/api/chat` wire states `api("ollama.chat")`; twelve of its sixteen cells whole, three registered in Phase 10 (its `/v1` route and mapped generation options) and `raw_beats_typed` in Phase 5 (it needs the wire's `RawAt::Split`)). Ceiling 974 → 937. **Phase 4 is complete** — all twenty-one extensions are in, and §12.3's provider-setter deletions are registered in the phases that can land them (a setter may only go once its wire reads the typed option through `Merge.param`): Gemini's Interactions `previous_interaction_id`/`agent`/`agent_config` in Phase 9, the Responses `store`/`conversation` in Phase 8, Bedrock's `guardrail` and Candle's overrides in Phase 15 |
| 5 | One raw shape: the reassembler and the driver's one-step fold | **in progress** — slice 1 landed 2026-11-24: the **`ReplyExtras` door** (`CompletionResponse#api`/`#raw`/`#extras`/`#extras_lossy`, with `Wire::Reply#api` from the descriptor), draining nineteen registered cells (ceiling 937 → 918) in `spec/crig/completion/reply_extras_door_spec.cr`. slice 2 landed the same day: the **document mechanism** (`Wire::Document::{Reassemble, Unreassembled, Reassembling}`, the walk over the nine completion wires, and the driver recording `opened.document || reassembler.finish` after handing every frame to it). slice 3 (also 2026-11-24) made `Reassemble` frame-typed and had **every** wire name its own reassembler, fed the reassembler from the **streamed** path too (`WireStreamed#step` + `Streamed#reply_document`), and landed the first family rebuild — **Ollama's** `Wire::ChatDocument` (7 cells), which deletes the decoder's interim `native_record`. slice 4 (2026-11-24) landed **OpenAI Responses'** document (`ResponsesDocument`: lifecycle responses, item-filled output, beside fields, whole bodies) with `ResponsesClassifier.route`/`classify` — the one shape door the decoder and the document share — 13 cells, the decoder's `writer.raw` deleted, and 16 ledger rows drained (ceiling 918 → 902). slice 5 (same day) landed **Cohere's native chat document** (`ChatDocument`: parts, plan, calls and citations by index, log probabilities, the end's reason and usage; upstream's event vocabulary classified, `Crig::JSONUtils.lenient_u64` shared) — 7 cells, 4 rows drained (ceiling 902 → 898). slice 6 landed **Anthropic's Messages document** (`MessagesDocument`: blocks by index, streamed tool input settled at the block's stop, citations, usage folded over the skeleton, a `fallback` block kept) with `MessagesEvent#fields` and `Operation::Completion.merge` — 7 cells across all five Messages dialects, 9 rows drained (ceiling 898 → 889). Left, in order (detail in `plans/v44.md`'s Phase 5): the **five remaining family documents** smallest first — Interactions 237, Gemini GenerateContent 259, route 273, **Chat 394** (the one the nine OpenAI-shape streamed-parity cells wait for), and Cohere's wire router 55 (which waits on Chat) — each replacing its decoder's `writer.raw`; then the one `raw` shape and those parity cells, `test_utils/raw_parity`, the driver's one-step fold, the serde wall, and Ollama's `raw_beats_typed` (`RawAt::Split`) |
| 6 | History replay, native provenance and citations | not started |
| 7 | Streamed tool-argument deltas and the stream/transcript surface | not started |
| 8 | OpenAI family | not started |
| 9 | Gemini family | not started |
| 10 | Anthropic, Cohere and Ollama | not started |
| 11 | Remaining providers and the OpenAI-compatible read-through | not started |
| 12 | Tools, media contents, errors and JSON utilities | not started |
| 13 | Vector stores, embeddings and loaders | not started |
| 14 | Observe, telemetry, serve and effect | not started |
| 15 | Non-core companion crates: scope decisions | not started |
| 16 | Corpus, inventory reconciliation and release gate | not started |

## Exit conditions

1. Every `plans/v44.md` item is checked, or its behavior is registered in the
   phase that owes it (**Deferred into this phase**, with the upstream
   reference, the standing-in file and the spec that must stay green).
2. `plans/inventory/rust_port_inventory.tsv` is re-based on the v0.44.0 pin —
   no row names a symbol the tree lacks, every `crystal_refs` file exists, and
   the three source-guard specs from Phases 2 and 4 (options mapping, options
   precedence, extras off the decode path) plus Phase 3's catalog guard are
   green. The 937 `missing` rows are the drain: each leaves the bucket by
   naming the cell that covers it or the gap and its phase, and the marker
   ceiling in `spec/crig/ledger_triage_spec.cr` reaches 0 by the release gate.
3. `make format`, `make lint`, `make test`, `make inventory`,
   `scripts/ensure_parity_plan.sh` and `scripts/verify_parity_adversarial.sh`
   are green against `crates/rig-core` at
   `2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`.
4. `shard.yml` says `0.44.0`, `CHANGELOG.md` records the port, and `v0.44.0` is
   tagged — in that order, in the closing commit.

## Registered divergences (candidates, decided when the phase lands)

These are the Rust devices this release leans on that Crystal cannot restate.
Each becomes an `intentional_divergence` row only with its rationale, not by
default:

- `#[non_exhaustive]` (#2735) — no attribute, and no refusal arm either: an
  exhaustive `case … in` rejects an `else` and fails to compile when a member is
  added, so growth breaks every consumer instead of being non-breaking for a
  downstream wildcard. Guard: the exhaustive cases plus the member walk in
  `spec/crig/completion/non_exhaustive_guard_spec.cr` (Phase 1).
- `PartialEq<ToolName> for str` (#2689) — `String#==` resolves before any type
  can answer for it, so the port compares name-first (`name == "add"`) instead of
  reopening `String` (Phase 1).
- `ToolName::new_unchecked`'s `debug_assert` (#2689) — Crystal has no debug-only
  build, so a caller-proven name pays the same one `empty?` check (Phase 12).
- "no default implementation" for `map_options` — `E0046` upstream; an
  `abstract def` plus a conformance walk in the port (Phase 2).
- `FinalBody`'s private field as the only request-bytes door — an immutable
  value with one door plus a source-guard spec (Phase 2).
- Module-visibility isolation of `providers::*::extension` — a source-guard spec
  (Phase 4).
- `VerifyClient`/`VerifyClientDyn` (`src/crig/client/verify.cr`) — upstream
  deleted `src/client/verify.rs` in v0.44.0 and kept only the `operation::Verify`
  operation. The port keeps the capability traits as its ergonomic door (a host
  holding a client verifies without naming a wire) and records that as the
  divergence; the client layer they belong to is Phase 12's to reshape
  (Phase 3, decided 2026-11-24).
- `pub(crate)`/`pub(super)` visibility in the catalog — Crystal has no crate-wide
  visibility, so `CatalogOnly`, `ProviderId#served_by`, `Catalog::Row`,
  `Catalog#find_vendor` and the module-level `lookup`/`lookup_snapshot`/
  `reads_images_or`/`split_reference`/`vendor_of`/`undated` are public where
  upstream keeps them internal. The observable behavior is unchanged: they are
  the doors the port's own wires will call, and the type is data (Phase 3).
- `Emit = Free` keeping `raw` away from a completion decoder — the writer is the
  only owner of `raw` (Phase 5).
- The wasm auth forks (`chatgpt`/`copilot`) — deleted upstream, not portable
  (Phase 8).
