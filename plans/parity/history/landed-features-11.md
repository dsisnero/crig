# Landed feature history — part 11

**Status: archived snapshot (2026-11-28).** Historical figures and next steps
are preserved as recorded; resume only from [the live roadmap](../../parity.md).

- Phase 13 — Gemini's model-listing wires, and the family's triage closed.
  The listing route had no wire: `Wire::Models` (GenerateContent, credential as
  the query's last pair) and `Wire::InteractionsModels` (the same route, the
  credential in an `x-goog-api-key` header) now share `ModelsDecoder`, which
  folds a page into its models — `baseModelId` or the resource name without
  `models/`, the display fields and published limits — and drops an empty cursor
  instead of re-sending it; both store as their configuration alone. Coverage:
  `spec/crig/providers/gemini/wire/models_spec.cr` (6 cells, red first). The
  completion and cached-request cells map, and the remaining 24 Gemini rows are
  a documented gap registered in **Phase 9's deferred list**: the
  GenerateContent, embedding and Interactions wires (the port still drives
  completions and embeddings through the legacy client path, and Phase 8's
  `Model::caching` waits on GenerateContent too). The triage ratchet moves to
  862. Next: the OpenAI family.

- Phase 13 — Gemini's cached-content surface, verified whole. The builder
  (`NewCachedContent`) carries upstream's `new`/`content_block`/`tools`/
  `tool_config`/`display_name`/`expiry` with `CacheExpiry.ttl`/`expire_time` and
  Gemini's duration encoding, the wire (`Wire::CachedContents`) the
  create/list/get/update/delete methods and its stored form, and the listing
  page `entries`/`next_page_token`/`resource`. The seven exhaustive-validation
  cells map onto `cached_content_spec.cr` and the serialized-wire cell onto
  `wire/wire_storage_spec.cr`; the one cell without a counterpart — content
  blocks accumulating in order — is now ported. The triage ratchet moves to 928.
  Next: Gemini's remaining rows (the Interactions DTOs and the
  completion/embedding/model-listing cells).

- Phase 13 — Gemini's module and caching surfaces, and the text-signature gap
  they hid. Most rows mapped (`GeminiConfig` and its constructors/env/base-URL,
  the API-key variable, `GEMINI_API_BASE_URL`, `Caching::AutoCache`), but the
  extras constants and helpers were missing — and with them a Gemini **answer
  text's signature was lost both ways**: a reply's `thoughtSignature` on a
  non-thought text part was dropped when the turn folded into core content, and
  a replayed signed text was encoded without it, which the service can reject.
  The helpers now live in `src/crig/providers/gemini/text_signature.cr`
  (`GEMINI_TEXT_EXTRAS_KEY`/`GEMINI_RAW_CONTENT_KEY`,
  `text_signature_extras`, `text_thought_signature`, `text_signature_at`), the
  fold records the signature on the text's own `gemini` extras and the encoder
  reads it back onto the part. Coverage:
  `spec/crig/providers/gemini/text_signature_spec.cr` (4 cells, red first). The
  triage ratchet moves to 949. Next: the rest of the Gemini family (cached
  content, the Interactions DTOs, and the completion/embedding cells).

- Phase 13 — the Anthropic family, verified whole. Every `missing` row has a
  ported counterpart — the configuration and its env/dialect/base-URL/version/
  beta setters, the dialect table (`Dialect`, `Quirks`, `MaxTokens`, the
  registry and the five gateways), `ModelsPage`, `MessagesDecoder`, and the
  wire's caching/strict-tools opt-ins — and every upstream cell maps to an
  Anthropic cell. One coverage gap was closed: two `tool_use` blocks with an
  empty id in one stream must stay two calls (upstream's
  `an_empty_tool_use_id_is_minted_not_keyed_on_the_empty_string`); the behavior
  already held, so the cell is characterization. The same pass corrected the
  wire spec's header, which still claimed the port refused streamed requests
  after `plans/v43.md` had closed that divergence. The triage ratchet moves to
  959 — its own bump was among the writes the volume's drop lost, so the chain
  is re-stated whole. Next: the Gemini family.

- Phase 13 — the Copilot family, and the two gaps it closed. Verification found
  most rows to be mappings onto the port's `Client` + `CompletionModel` +
  catalogue-wire split, but two were real. **Routing** used a fixed list of
  codex model names where upstream asks whether the model's *name* contains
  `codex`, so a codex model the build had never listed would have taken the Chat
  route against the editor's Responses endpoint — `codex_model?` now states
  upstream's rule, and the unused `CODEX_MODELS` constant (whose only test was a
  tautology) is gone. **The chat route's wire options** (`with_strict_tools`,
  `with_tool_result_array_content`, upstream `CopilotWire`'s opt-ins) had no way
  in; `CompletionModel` now carries both and passes them to `ChatWire`.
  Coverage: two new cells in `spec/crig/providers/copilot_wire_model_spec.cr`,
  red first. The triage ratchet moves to 1,004. Next: the Anthropic family.

- Phase 13 — the Cohere family, the first provider family closed. Verification
  found no behavior gap: every `missing` row has a ported counterpart
  (`CohereConfig`, `Chat`, `Embeddings`/`with_input_type`, `ImageEmbeddings`,
  both decoders, the nine streaming events and six delta carriers, the
  `FloatEmbeddings`/`ImageEmbeddingReply` replies), and every upstream cell maps
  to a cohere cell, so the 34 rows now name their homes. `EmbedReply` stays
  `partial` (the reply/error-envelope split is modeled inline in
  `EmbeddingsDecoder` rather than as a typed event). With it came one
  correction: the chat wire's spec header still claimed the wire refused
  streamed requests and registered a divergence that `plans/v43.md` had already
  closed. The triage ratchet moves to 1,037. Next: the Copilot family.

- Phase 13 — the tool-context cluster, and the two gaps it uncovered. The
  value surface of `ToolContext` was already ported, so its 25 migrated cells
  now name `spec/crig/tool/context_spec.cr`, with the ones about a *serialized*
  context marked `partial` (the port's context is not a document). Two real
  gaps were fixed: `ToolContext#inspect` rendered every value through the
  default form, where upstream's `Debug` prints the slot keys only — a host
  could log host data; and `tool/result.rs`'s `into_result` and `with_output`
  were missing, the second being how a host rewrites what the model reads while
  keeping the failure it received. Coverage: one new cell in
  `spec/crig/tool/context_spec.cr` and two in
  `spec/crig/tool/result_spec.cr`, red first. The three layers the port cannot
  express yet — dispatch scopes, the published-context handshake and tool
  liveness (13 rows) — are registered in Phase 12's deferred list. The triage
  ratchet moves to 1,071. Next: the provider families, starting with Cohere.

- Phase 13 — the wire fold's writer surface, and the tool context's emptiness.
  `operation/completion.rs` turned out to be a mapping, not a gap: the port's
  `Operation::Turn` has upstream's every part, operation and carrier (the part
  handle replaced by a slot index), so its 27 rows now name `Turn`, `Seal`,
  `Finish` and `Operation::Completion` with the cells that drive them. One real
  divergence came from `tool/context.rs`: `ToolContext#empty?` asked only the
  inbound map while upstream's `is_empty` checks both, so a context holding
  only published result metadata read as empty — it now checks both, with
  `#size` still counting inbound values as upstream's `len` does. Coverage:
  `spec/crig/tool/context_spec.cr` (a new cell, red first). The triage ratchet
  moves to 1,130. Next: the rest of `tool/context.rs` and the tool clusters,
  then the provider families.

- Phase 13 — the rest of `src/completion/`, whose group is now fully triaged.
  The eight `completion/request/tests.rs` cells were already covered by
  `request_validation_spec.cr` and `usage_presence_spec.cr`, and the method-form
  rows had landed counterparts, so these were re-points — except one real gap:
  `ToolDefinition`'s constructor accepted an empty name, which upstream's
  `ToolName` argument makes impossible, so a definition with no name (a tool the
  model can never call) could reach the wire. It now refuses one, while a stored
  definition still decodes through its plain `name` field as upstream's struct
  does. Coverage: `spec/crig/completion/tool_definition_spec.cr` (3 cells, red
  first). The triage ratchet moves to 1,159. Next: `operation/completion.rs`'s
  fold surface, the last big `src/` cluster.

- Phase 13 — the request builder's plain-value cells, and the provider-tool
  ordering they exposed. Porting `completion/request/plain_value_tests.rs`'s
  builder cells (`spec/crig/completion/request_builder_plain_value_spec.cr`,
  10 cells, red first) found that provider-hosted tools could not be replaced:
  the builder merged them into `additional_params` at `build`, so a later
  `additional_params` naming `tools` still sent them and a `nil` re-materialized
  them. `Request.provider_tools_in_params` now appends a hosted tool where
  upstream does — as the tool is added — and the builder drops its list when a
  payload names `tools`, so a later payload replaces or clears them. The two
  preamble cells stay unported and are **registered in Phase 1's deferred
  list**: the port keeps the preamble as a field rather than inserting a system
  message, so a second `preamble` collapses to the last instead of adding a
  system turn ahead of the first. The triage ratchet moves to 1,173. Next: the
  rest of the ledger's triage, a family at a time.

- Phase 13 — the message helpers, and the accessor rows behind them. Three
  upstream helpers had no port counterpart:
  `Message.ordered_assistant_content`, `Message.canonical_streamed_choice` and
  `Message.tool_results` are now ported in
  `src/crig/completion/message_helpers.cr` (a file of their own, so the message
  types and the helpers that assemble them stay separate), with
  `spec/crig/completion/message_helpers_spec.cr` (4 cells, red first) — they are
  characterization, since upstream ships the helpers without cells. The other
  23 rows were stale: the behaviour had landed under another name
  (`Message#replays_to` for `replayable_to`,
  `CompletionRequest#system_instructions`, `Usage#is_reported?`,
  `FinishReason#no_answer_message`, `ToolCall#result`, `SealedReasoning`) or in
  the already-ported `cache_cost.rs`/`handle.rs` pair (`CacheCost`/`CacheRates`
  arithmetic, `ModelRef`), so each now names its landed cell. The triage ratchet
  moves to 1,185. Next: the rest of the ledger's triage, a family at a time.

- Phase 13 — the message-identity family, and the two invariants it registered.
  The port carried identity as ordered parts (`ToolCall#id`, an optional
  `ProviderCallId`, `wire_call_id`) rather than upstream's tagged `CallId`, and
  the one piece of behaviour missing from it was `ToolCall#result`: a result is
  now built from the call it answers, copying its id, provider slots and name,
  so the pair cannot drift. `spec/crig/completion/tool_call_identity_spec.cr`
  (4 cells, red first) covers it with the provider-id, dual-wire, local
  round-trip and empty-correlator cells from `message/tests.rs`. Two invariants
  upstream states in its types are **registered in Phase 1's deferred list**
  rather than half-ported: a tool name is never empty (only `ToolResult`
  refuses one today, and the streamed delta's placeholder `ToolFunction.new("",
  …)` blocks moving the rule onto `ToolFunction`), and a legacy `ToolCall`
  carrying a bare `call_id` beside `id` still parses (the identity migration
  onto `ProviderCallId` is unfinished). The triage ratchet moves to 1,211.
  Next: the rest of the ledger's triage, a family at a time.

- Phase 13 — the request builder's shadowed typed fields. A passthrough
  parameter that names a typed field was sent beside the typed one with no
  signal, so a caller's `additional_params` could override `temperature`,
  `max_tokens`, `tool_choice`, `model` or `tools` invisibly. Upstream's
  `shadowed_typed_fields` (#2600) now reports the intersection with the fields
  the request sets, and every builder setter warns with upstream's two
  wordings — the provider decides how `tools` and `response_format` combine,
  the rest it overrides — with `tools` warning once, when the first tool
  arrives. Coverage: `spec/crig/completion/shadowed_typed_fields_spec.cr`
  (6 cells; the intersection cell ported from `request/tests.rs`, the rest
  captured through `Log.capture`). The triage ratchet moves to 1,237. Next: the
  rest of the ledger's triage, a family at a time.

- Phase 13 — the completion response's plain-value accessors. `CompletionResponse`
  had no `text`, `reasoning`, `tool_calls` or `message`, so every caller
  filtered `choice` itself while upstream reads a turn back through those four
  (`completion/request.rs`, #2600). They are ported with the `reasoning_text`
  helper they need: text parts and reasoning text/summaries join in order with
  no separator and encrypted or redacted reasoning contributes nothing (the
  port's newline-joined `Reasoning#display_text` stays the telemetry form), the
  calls come back in order, and an empty choice is no turn at all. Eight ledger
  rows now name it — `request.rs::{text, tool_calls, reasoning}`, whose
  `reasoning` row had been mis-triaged as a move from xAI, and the five
  `request/plain_value_tests.rs` cells. Coverage:
  `spec/crig/completion/plain_value_spec.cr` (5 cells). The triage ratchet
  moves to 1,239. Next: the rest of the ledger's triage, a family at a time.
