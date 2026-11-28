# v0.44 session notes — part 4

**Status: archived snapshot (2026-11-28).** Historical figures and next steps
are preserved as recorded; resume only from [the live roadmap](../../parity.md).

- **Phase 4, slice 21** — Cohere's extension:
  `src/crig/providers/cohere/extension.cr` — the marker
  (`Providers::Cohere::Extension`, keyed by `Providers::Cohere::PROVIDER_NAME`),
  `CohereOptions` over the shared `*` section (the two penalties) and the native
  `"cohere.chat"` section (`citation_options.mode` as a nested object,
  `safety_mode`, `priority`, `k` and `logprobs`), `CitationMode`/`SafetyMode`
  spelling their SCREAMING_SNAKE words, and `CohereExtras` carrying the reply's
  `id`, `finish_reason`, billed units, tokens, `cached_tokens`, tool plan and log
  probabilities. The chat wire now states `api("cohere.chat")` — the native API
  it already encodes (`/v2/chat`) — which is what keys the section. **Two
  findings**: the extras' `BilledUnits`/`Tokens`/`Logprob` are stated **inside
  `module Extension`**, as upstream scopes them, because the family-level
  `Cohere::BilledUnits` name is already declared **twice** (the embedding reply's
  type and the legacy chat reply's, whose fields differ), so naming them at family
  level would read one shape where the other was meant — registered in Phase 10
  with the legacy reply types' retirement; and the marker's key cannot be checked
  against the catalog yet, because `ProviderId.catalog("cohere")` names no
  selection and `Catalog.builtin` therefore drops Cohere's whole section
  (1,422 of 1,492 rows), so the conformance walk carries an explicit
  native-only key list that Phase 11 deletes and the spec asserts the key equals
  the name the wire reports instead. Cells:
  `spec/crig/providers/cohere/extension_spec.cr` (11 — the marker, the shared
  penalties, all five native options, the section partitioning, raw above the
  typed layer, the reserved-leaf walk, and the extras read from the built native
  reply upstream builds too, including the wrong-shape error). Three cells stay
  `missing` in **Phase 10**: both `…_goes_to_both_routes` cells and
  `the_native_section_goes_only_to_the_native_route` need the Compatibility API
  route this build has not landed yet. 27 ledger rows drained, ceiling
  1,037 → 1,010.
- **Phase 4, slice 22** — Venice's extension:
  `src/crig/providers/venice/extension.cr` — the marker
  (`Providers::Venice::Extension`, keyed by `Providers::Venice::PROVIDER_NAME`),
  `VeniceOptions`/`VeniceShared` over the one shared `*` section
  (`venice_parameters`, the block five parameter setters forward into, and a
  top-level `prompt_cache_key`), and `VeniceExtras` — the echoed block and the
  request's cost. **The reuse the plan predicted was real**: `WebSearchMode`,
  `VeniceParameters` and its nine setters, `VeniceParametersEcho`,
  `WebSearchCitation` and `Cost` all already carried these shapes, so nine of
  its declaration rows are re-pointed rather than written, and `Cost`'s reader
  gained the whole-number case (`"diem": 0`) Venice actually sends. Two shape
  differences are recorded, not changed: the port's echo groups its fields under
  `parameters` where upstream's is flat, and the citation/cost types default to
  empty/zero where upstream's are optional. Cells:
  `spec/crig/providers/venice/extension_spec.cr` (14 — the marker, the nine
  parameter cells, the top-level key, the reserved-leaf walk, the field-setter
  law with its accumulate-from-empty half, and the extras read from
  `venice/agent/completion_smoke`). One cell stays `missing` in **Phase 5** (the
  response door) and its streamed twin was already registered there. 36 ledger
  rows drained, ceiling 1,010 → 974.
- **Phase 4, slice 23** — Ollama's extension, the last one:
  `src/crig/providers/ollama/extension.cr` — the marker
  (`Providers::Ollama::Extension`, keyed by the `PROVIDER_NAME` the family
  already had), the shared `*` section (`keep_alive`, a kind over a duration
  string or a number of seconds, the port's way of stating upstream's untagged
  enum) and the native `"ollama.chat"` section (the nested `options` object of
  eight model parameters with `#empty?`, plus `logprobs`/`top_logprobs`), with
  `OllamaExtras` reading the daemon's own record fields — the model, the done
  reason, four durations, three token counters and the recursive `Logprob`
  (`bytes` as an integer array, `top_logprobs` holding its own kind). Its
  `/api/chat` wire now states `api("ollama.chat")`. **That wire is the only
  route this build has**, so four cells are registered rather than weakened:
  three in **Phase 10** (`keep_alive` on both routes, the native section skipped
  on `/v1`, and the model parameters joining the ones the mapped generation
  options write) and `raw_beats_typed` in **Phase 5** — its raw `num_ctx` lands
  inside `options` only once the wire states `RawAt::Split` — with their portable
  halves pinned in the spec. Cells:
  `spec/crig/providers/ollama/extension_spec.cr` (17 — the marker, the
  `keep_alive` native half, the eight parameters, the one-object law, both
  top-level knobs, the raw-top-level half, the reserved-leaf walk, the extras
  read from the record upstream builds, and the section partitioning). 37 ledger
  rows drained, ceiling 974 → 937.
- **Phase 3, slice 1** — `ProviderId`'s catalog variant:
  `src/crig/providers/registry/catalog_only.cr` (`CatalogOnly` +
  `CatalogOnly::ALL`: `aws_bedrock`, `vertexai`, `gemini-grpc`, `candle`,
  `voyageai`, each with its companion crate and credential flag), and
  `provider_id.cr`'s explicit `Kind::{Registered,CatalogOnly}` — `catalog`,
  `registered?`, `served_by`, a nilable `format`/`config`/`api_key_env`, and a
  `vendor`-only spelling that reads back. `ProviderRef.registered` refuses a
  catalog-only id with `SelectionError.unknown` (a reference names a preset), and
  `ProviderConfig.for` states the same gap on the other door. Ceiling
  1,687 → 1,684 (three rows: `func::catalog`, `func::is_registered`,
  `test::a_catalog_only_id_describes_itself_and_round_trips`).

- **Phase 5, slices 1–3** (2026-11-24) — the phase's mechanism, three commits:
  the **reply-extras door** (`Wire::Reply#api` from the descriptor,
  `CompletionResponse#api`/`#raw`, `#extras(provider, reader)` and
  `#extras_lossy`; nineteen registered cells drained in
  `spec/crig/completion/reply_extras_door_spec.cr`, ceiling 937 → 918); the
  **document mechanism** (`src/crig/wire/document.cr`'s
  `Reassemble`/`Unreassembled`/`Reassembling`, frame-typed and named by every
  wire, with `Driver.feed` handing every frame to it before the decoder and
  `Driver::Model` recording `opened.document || reassembler.finish`); and the
  **streamed half plus the first family rebuild** (`WireStreamed#step` and
  `Streamed#reply_document` feed and read it too, and
  `src/crig/providers/ollama/wire/chat_document.cr` rebuilds the `/api/chat`
  body, deleting that decoder's interim `native_record` — 7 cells).

- **Phase 5, slice 4** (2026-11-24) — **OpenAI Responses' document and the
  classifier both doors share**: `src/crig/providers/openai/responses_api/
  document.cr` (`ResponsesDocument`: the latest lifecycle event's response, a
  terminal final with the status its event names, an empty `output` filled from
  done items by index, fields beside a lifecycle `response` kept, a whole body
  as it stands) and `classifier.cr` (`ResponsesClassifier.route` for the shape
  alone — sentinel, bare `error`, a modeled frame, the unary body, the error
  envelope — and `classify` on top of it for the typed chunk the decoder folds).
  Two findings beyond the port: the document needs the shape door because a
  codex frame the decoder **repairs** (no envelope indices) is still part of the
  document, and upstream's classifier never typed-decodes at all; and
  `response.queued` is a lifecycle event upstream knows, so
  `ResponseChunkKind::ResponseQueued` landed and the decoder folds it as
  non-terminal. The Responses decoder's `@document`/`writer.raw` is deleted —
  that wire's document has one owner. 13 cells in
  `spec/crig/providers/openai/responses_api/document_spec.cr` (the eleven
  upstream `document/tests.rs` cells, a non-object frame, and the streamed raw
  through the HTTP transport), `spec/crig/providers/chatgpt_streamed_reply_spec.cr`
  strengthened to the verbatim terminal object (`raw` is now the provider's
  frame; the typed round trip drops an empty `annotations` list), and 16 ledger
  rows drained — the 12 Responses rows plus the three `wire/document.rs` rows the
  mechanism had left marked, ceiling 918 → 902.

- **Phase 5, slice 5** (2026-11-24) — **Cohere's native chat document**:
  `src/crig/providers/cohere/wire/chat_document.cr` is `ChatDocument`, the
  `/v2/chat` body a stream of events adds up to (upstream
  `cohere/streaming/document.rs`'s `ChatResponse`): `message-start` gives the id
  and the message skeleton minus an empty `tool_plan`, content parts, calls and
  citations land at their stated index and append their deltas (text joins,
  objects fold, other non-null values replace, a `null` only fills an absent
  key), `tool-plan-delta` appends to the plan, `message-end` states
  `finish_reason`/`usage`, a frame's `logprobs` join the reply's, and a whole
  reply is its document. The vocabulary the document needed is upstream's
  `KNOWN_EVENT_TYPES`: `citation-start`, `citation-end`, `tool-plan-delta` and
  `debug` joined the classifier's list (the wire already knew `tool-plan`), so a
  citation frame is no longer reported as an unmodeled payload; turning a
  citation into a text block's `citations` and a plan into the call it describes
  stays Phase 10's. Upstream `json_utils::Lenient::as_u64_lenient`'s integer read
  became `Crig::JSONUtils.lenient_u64` (used here and by the Responses document).
  Cells: `spec/crig/providers/cohere/wire/chat_document_spec.cr` (7 — the three
  upstream cells that rebuild a reply from a stream, the fold rule, the
  treatment of `logprobs`, an empty stream, and the streamed reply's raw through
  the wire). 4 ledger rows drained, ceiling 902 → 898.

- **Phase 5, slice 6** (2026-11-24) — **Anthropic's Messages document**:
  `src/crig/providers/anthropic/wire/messages_document.cr` is
  `MessagesDocument`, the `Message` a streamed Messages reply adds up to
  (upstream `anthropic/streaming/document.rs`): `message_start.message` is the
  skeleton, each block places at its index (padding a gap with `null`), text,
  thinking and signature deltas append, `input_json_delta` fragments settle into
  the block's `input` at its stop (an empty object when none streamed, the
  opened input when the bytes do not parse), a `citations_delta` joins the
  block's `citations`, any other delta merges as the decoder merges it,
  `message_delta` folds its fields and cumulative `usage` over the skeleton (a
  `null` erases nothing, a gateway's zero input erases nothing), a whole
  `message` frame is the document, and a failed or cut reply keeps the message
  so far. Two shared pieces made it possible: `MessagesEvent` now carries the
  frame as the provider sent it (`fields`, the port's `MessagesEvent::fields`),
  and `Crig::Operation::Completion.merge` landed as upstream's
  `operation::completion::merge` (a delta folds by appending strings and
  extending arrays). Two findings: the wire's typed `MessageStart#usage` is
  strict where upstream's is partial (a `message_start` that states only
  `input_tokens` is corrupt here — the ported cells state both counters), and a
  `fallback` content block crashed classification (`Content.from_json_value`
  raised `MessageError` for an unmodeled block), so `Content::Kind::Fallback`
  now keeps the block verbatim and the wire writes it as the unknown payload it
  is; upstream's mid-output-fallback refusal is registered in Phase 10. Cells:
  `spec/crig/providers/anthropic/wire/messages_document_spec.cr` (7 — the
  stream/unary rebuild, all five Messages dialects' raw parity through the wire,
  server tools + fallback + container with the extras read from both documents,
  the usage fold, the failed/cut reply, a whole frame, and a gateway that skips
  the block starts). 9 ledger rows drained (the document, its seven cells, and
  the shared `merge`), ceiling 898 → 889.
