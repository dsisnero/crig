# Landed feature history — part 7

**Status: archived snapshot (2026-11-28).** Historical figures and next steps
are preserved as recorded; resume only from [the live roadmap](../../parity.md).

- Phase 12 — **the delivery vocabulary** (3 more bus rows): `EffectId` — the
  identity of one dispatch, transparent on the wire as the bare number, ordered so
  a replayer can order a restored log again, and rendered `effect:<n>` in a
  message — plus `Delivery` and `DeliveryKind`, the `delivery`-tagged
  outcome/cancelled/stream transitions a scheduled consumer observes, with the
  item count only the stream variant carries (a stream delivery without its count
  is refused rather than defaulted). Coverage: `spec/crig/effect/delivery_spec.cr`
  — upstream's `effect_id_is_transparent_and_ordered` and both wire directions,
  red first. **The outcome payloads did not come with it**: `EmbedOutputs` needs
  `Embeddings::EmbeddingResponse`'s wire form (the port's carries a `raw` and a
  stamp but no serialization), and `Outcome` needs a decision on how a normalized
  `CompletionResponse(T)` — generic here, holding its raw reply — crosses a bus
  whose upstream form is not generic. Both are recorded in `plans/v43.md`'s
  effect-bus item with their next steps.

- Phase 12 — **the effect row algebra**, the bus item's first buildable piece
  (9 ledger rows: `EffectFamily`, `EmbedModality`, `FamilyDescriptor`,
  `HandlerDescriptor`, `ToolEmbeddingDescriptor`, `EffectRow`, `RowGap`,
  `RowDiff` and `EffectRow.new`). `EffectRow` is the requirement a dispatch
  states — keys to the family each must be served as — with `insert`/
  `insert_if_absent`/`remove`/`get`/`contains_key?`/`keys`/`iter`/`len`/`empty?`,
  `subset_of?` (the first gap in key order, as a value) and `diff` (this row's
  entries first, then the other's extras, both in key order). Two details are
  load-bearing: **a family's label is not its wire spelling** — a tool reads
  `tool_call` in a message and `tool` in JSON, and the row's transparent
  serialization, the gap and the diff messages all read one or the other — and
  **the row is ordered**: Crystal's `Hash` iterates in insertion order where
  upstream's `BTreeMap` does not, so the sorted view is what `keys`, `iter`,
  serialization and diff order all read. `FamilyDescriptor` carries all seven
  variants' metadata and `#family` reads the kind back; its serde (and
  `HandlerDescriptor`'s) stays with the bus protocol, and both rows are `partial`
  for it. Coverage: `spec/crig/effect/row_spec.cr` — upstream's
  `a_row_is_checked_against_a_handler_table_and_names_its_first_gap` and
  `a_row_diff_names_every_difference`, plus the row's serialization and its
  one-entry-per-key rule, red first. Two named divergences: `subset_of?` for
  ameba's `Naming/PredicateName`, and the gap returned as a value rather than a
  `Result`. Next buildable piece: `ToolResult`'s wire form (its `ToolOutput` half has
  landed), then `Outcome`, which needs one decision (how a normalized
  `CompletionResponse(T)` crosses the bus) and `CompletionResponse`'s wire form.

- Phase 13 — **the last nine ledger rows, and the `in_progress` bucket reaches
  zero** (375 → 0 across the phase). The tail: the file loader's two cells
  (glob-read and in-memory bytes, already covered), the Hugging Face whisper and
  Perplexity sonar identifiers (which had no cell pinning their strings, so three
  and two respectively were added), `reasoning_constructors_and_accessors_work`
  (the port's cell covered three of upstream's six constructors; it now drives
  all six — plain text without a signature, `multi`, `redacted` with no first
  text, `encrypted` with no display text, and summaries with no encrypted
  content), and `reasoning_done_item_without_encrypted_emits_summary_only` (the
  port only tested an *empty* encrypted field; the new cell covers an item with
  **no** `encrypted_content` key at all and pins the one summary part under the
  item's id). The bucket now has its own guard: `spec/crig/ledger_triage_spec.cr`
  holds it at a hard zero beside the marker ratchet, so a row either names the
  cell that covers it or the gap it stands for. The ledger reads: 3,296
  `ported`, 179 `missing` (all registered in Phases 1, 3, 8, 9 and 12), 83
  `partial` and 165 `intentional_divergence`. Next: Phase 12's effect bus, the
  largest registered block.

- Phase 13 — **the request's document cells** (4 rows), and **one cell was only
  a substring check**. The two `Display` cells already pinned the whole
  rendering (id wrapper, sorted metadata line, trailing newline), and the
  "no documents" cell was there; but `test_normalize_documents_with_documents`
  was covered by a cell that asserted only the *count* of document parts and
  that one of them contained the text. Upstream pins the exact provider string —
  `<file id: doc-1>\nfirst\n</file>\n` — because that is what a provider receives,
  wrapper and newlines included, so a missing wrapper or a stray newline would
  change every request carrying a document and pass the port's cell. It asserts
  both documents' whole strings now. The bucket falls 13 → 9. Next: the file
  loader (2 rows).

- Phase 13 — **the epub loader** (4 rows), and **one cell was missing**. Three of
  upstream's cells were already covered (by-chapter with errors preserved, a
  single read, a read with its path); the fourth — `test_epub_loader_with_ignoring_errors`
  — chains `ignore_errors` at *both* levels, on the load and again on the chapter
  iterator, which is the only cell that proves a second filtering pass keeps the
  three chapters. Nothing else in the group showed a gap. Coverage: the new cell
  "ignores errors at both the file and chapter levels" in
  `spec/crig/loaders_spec.cr`. The bucket falls 17 → 13. Next: the request's
  document cells (4 rows).

- Phase 13 — **the two OpenAI `tests` groups** (10 rows), and **no gap**: the
  five strict-schema cells (`additionalProperties: false` on every object, all
  properties marked required, a `$ref` node stripped to `$ref` alone while its
  `$def` is still sanitized, `oneOf` rewritten to `anyOf`, and the recursion into
  nested objects) were already ported cell for cell in
  `spec/crig/providers/openai/openai_spec.cr`, and so were the five chat-request
  cells (the builder's model override winning over the client's model,
  `max_tokens` forwarded and omitted, the client's model when the request names
  none, and a request whose messages all filter out failing as a request error
  instead of being sent empty). Both groups were verified against upstream's
  bodies rather than re-derived from the row notes. The bucket falls 27 → 17.
  Next: the epub loader (4 rows).

- Phase 13 — **Gemini's `streaming/tests`** (6 rows), and **one gap behind
  them**: **a counter the metadata never carried was reported as zero**. Upstream
  maps every Gemini usage the one way (`From<&UsageMetadata>`): input is the
  prompt plus the hosted-tool prompt, output the candidates plus the thoughts,
  the total is their sum, and `cached_input_tokens`/`reasoning_tokens`/
  `tool_use_prompt_tokens` are **`Option`** — absent stays unknown. The port
  filled the three with `0` in *both* places it states the mapping
  (`UsageMetadata#token_usage` and the streamed chunk's `PartialUsage`), so a
  thinking-free reply claimed `reasoning_tokens: 0` rather than reporting
  nothing, and a recorded streaming cell had pinned that. Both now leave what
  Gemini did not send unknown, and `PartialUsage#token_usage` delegates to
  `UsageMetadata#token_usage`, so the two shapes cannot drift. Two cells were
  corrected rather than added to: the recorded streaming usage cell (its
  reasoning is now `nil`) and the five stream-decode fixtures, which spelled the
  finish reason `"Stop"` where Gemini sends `"STOP"` — the single-text-part cell
  now asserts the reason, as upstream's does, which is what exposed the fixture.
  Coverage: `spec/crig/providers/gemini/usage_metadata_spec.cr` (a new cell,
  red first) plus the corrected fixtures. The bucket falls 33 → 27. Next: the
  two OpenAI `tests` groups (10 rows).

- Phase 13 — **Cohere's `/v1/embed` reply** (8 rows), and **two gaps**. **A reply
  that did not carry `warnings` could not be decoded**: upstream's
  `Meta#warnings` is `#[serde(default)]`, but the port's field had only an
  `initialize` parameter default, and Crystal's `JSON::Serializable` reads a
  field's default off the *declaration* — so the default never applied and a
  documented reply (`meta` with `api_version` and `billed_units` alone) raised
  `Missing JSON attribute: warnings`. It is declared with the default now.
  **`BilledUnits` could not describe an image embed**: upstream keeps the token
  counters optional (an image embed bills `images`, never tokens), defaults
  `search_units`/`classifications`/`images`, maps a usage whose total is the sum
  of whichever counters were billed, and renders a `Display` naming images only
  when billed. The port had non-optional counters that read `0` when absent,
  no `images` at all, and neither helper — so an image embed's billing was
  dropped and an unbilled counter was reported as zero. All four landed, with
  the text and image embedding wires now sharing that one type (the wire's
  private `EmbeddingBilledUnits` duplicate is retired), which is how upstream
  spells it. Coverage: `spec/crig/providers/cohere/embedding_reply_spec.cr`
  (6 cells; the units and the warnings cells red first). The bucket falls
  41 → 33. Next: Gemini's `streaming/tests` (6 rows).

- Phase 13 — **`json_utils/tests`** (8 rows), and **the only gap was evidence**:
  `merge` and `merge_inplace` had no cells at all, so nothing pinned the rule
  the whole request builder leans on — merging combines two JSON objects key by
  key, the second wins a shared key, `merge` returns a new value while
  `merge_inplace` mutates its receiver, and a non-object operand is left alone.
  Both cells are new (`spec/crig/json_utils_spec.cr`), with the receiver-untouched
  and overwrite checks upstream's own cells imply. The other six rows map to
  cells that already existed under combined names: the three
  `parse_tool_arguments` shapes (empty, whitespace-only, whole JSON — an empty
  or whitespace argument string is `{}` so a streamed call with no arguments
  settles rather than failing) and the three `deserialize_maybe_stringified`
  shapes (a JSON-encoded string, a value that already arrived as an object, an
  empty string as `{}`). The bucket falls 49 → 41. Next: Cohere's
  `embeddings`/`mod.rs` (8 rows).

- Phase 13 — **the DeepSeek family** (8 rows), and **two gaps**. **The reply's
  identity was dropped**: upstream's `providers/deepseek.rs::CompletionResponse`
  keeps `id`, `model`, `object` and `system_fingerprint` beside its choices and
  usage, and its own doc says decoding retains "the remaining content and
  metadata"; the port's type had only `choices` and `usage`, so the legacy
  normalized reply reported neither a `response_id` nor a model. **A cut-off turn
  could not be decoded at all**: upstream deserializes `choices` through
  `deserialize_choices_dropping_incomplete_tool_calls`, which — under an
  output-length finish — drops a tool call whose arguments never closed, because
  the budget cut it off, rather than failing the whole reply. The port parsed
  every call's arguments eagerly, so a truncated DeepSeek turn raised a JSON
  parse error and its content and usage were lost. Both are fixed: the metadata
  is read and reported, and `Choice` passes the truncated terminal down so the
  call is dropped (a *finished* reply with unparseable arguments still fails, as
  upstream's `Length`-only rule states). The rule matches what the port already
  applies inline for OpenAI Chat and OpenRouter. The rest maps: `Usage` with its
  five counters and two detail blocks (all defaulted), `Choice`, `Function`'s
  stringified arguments and `ToolType`. Coverage:
  `spec/crig/providers/deepseek/completion_response_spec.cr` (4 cells; the
  metadata cell and the truncation cell red first). The bucket falls 57 → 49.
  Next: `json_utils/tests` (8 rows).

- Phase 13 — **`ollama/tests`** (8 rows), and **one cell was weaker than
  upstream's**. The group is otherwise wholly covered — the thinking cells
  (present, empty, streamed, beside tool calls), the message conversion, the
  `think`/`keep_alive` split and the `format` schema cells all existed and match
  upstream's bodies — but `test_tool_definition_conversion`'s port cell asserted
  only the `type` field, the name and one parameter's type, where upstream also
  pins the **description** and the whole parameter schema (a two-property object
  with an enum and both required keys). The source preserves all of it, so a
  conversion that dropped the description or narrowed the schema would have
  passed: the cell now asserts the description, the `format` property's enum and
  the required list, as upstream does. No new cells, so the suite stays at 3,740
  examples. The bucket falls 65 → 57. Next: `deepseek` (8 rows).
