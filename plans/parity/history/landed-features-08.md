# Landed feature history — part 8

**Status: archived snapshot (2026-11-28).** Historical figures and next steps
are preserved as recorded; resume only from [the live roadmap](../../parity.md).

- Phase 13 — **the VoyageAI family** (11 rows), and one gap in it:
  **`Usage` required a counter Voyage does not send**. Upstream's
  `providers/voyageai.rs::Usage` is `{ total_tokens }` — every token of an
  embedding is input, so there is no prompt/output split — while the port
  declared `prompt_tokens : Int32` as a required field. A documented
  `/v1/embeddings` reply (`"usage":{"total_tokens":8}`) therefore failed to
  decode, and the legacy `embed_texts` path raised a `JSON::SerializableError`
  on every real response. `Usage` carries `total_tokens` alone now, and the cell
  driving the route's documented reply was red first. `VoyageExt` and
  `VoyageBuilder` — empty structs left from the pre-v0.43 shape, referenced
  nowhere — are retired in the same pass. The rest maps: the seven embedding
  identifiers and `model_dimensions_from_identifier` (1536 for `voyage-code-2`,
  1024 for the other six, `nil` for an unknown model), `EmbeddingData`,
  `EmbeddingResponse`, and the rerank reply types (already covered by
  `spec/crig/providers/voyageai/wire/`). Coverage:
  `spec/crig/providers/voyageai/embedding_response_spec.cr` (4 cells; two red
  first). The bucket falls 76 → 65. Next: `ollama/tests` (8 rows).

- Phase 13 — **`model/listing/tests`** (13 rows), and one live gap behind them:
  **the response-body preview was not lossy**. Upstream previews a failed
  listing's body through `String::from_utf8_lossy`, so a body that is not valid
  UTF-8 (a gzip page, a mis-encoded reply) still yields a valid string with each
  bad sequence replaced. The port built the preview with `String.new(bytes)`,
  which keeps the invalid bytes: the listing error's own message was then an
  invalid string — the shape that fails when it is serialized into an
  `ErrorReport` or written into a telemetry record, which is exactly where a
  listing failure ends up. `format_response_body_preview` scrubs now, and the
  cell driving it was red first. The rest of the group maps, with two cells
  strengthened while verifying them: the `ModelInfo` round-trip now carries
  upstream's `max_output_tokens` (a dropped field could not be noticed before)
  and the truncation cell pins the exact `\n...<truncated 3 bytes>` suffix
  instead of merely containing it. Coverage: `spec/crig/model_spec.cr` (16
  cells). The bucket falls 89 → 76. Next: `voyageai` (11 rows).

- Phase 13 — **Cohere's completion family** (21 rows), where the pass found
  **five** gaps, four of them visible to a caller. **The usage mapping invented
  counts**: a reply reporting only `output_tokens` was normalized to
  `input_tokens: 0` plus a total, where upstream leaves an omitted counter
  unknown and needs both halves for a total — and the billed-units `token_usage`
  the port carried (which reports exactly the numbers upstream does not) is
  retired. **A `system` message in the chat history was dropped**:
  `from_core_message` returned an empty list for it and the request only
  re-inserted the legacy `preamble` field, so a system message a caller put in its
  own history never reached Cohere; its decode direction rebuilt it as a *user*
  message. **A document's `data` was not key-sorted**, so the same document built
  in another order encoded to different bytes and moved the prompt-cache prefix.
  **`WireIds` was never applied**: a rig-issued tool id went out verbatim — a
  fresh random id per build — where upstream spells it a request-local alias
  `tool-<n>` shared by the call and its result, so one conversation encoded to a
  different body every time; a provider-issued call could also lose its provider
  id. In the stream decoder, **three narrower ones**: a call whose assembled
  arguments never parse failed the whole reply where upstream drops it
  (`IfMalformed::Drop`) and finishes; a `tool-call-start` that did not state its
  id, function, name and arguments opened a call upstream ignores; and an empty
  unary reply id became `""` where upstream filters it out. Coverage:
  `spec/crig/providers/cohere/usage_mapping_spec.cr` (6 cells),
  `.../request_conversion_spec.cr` (5) and three cells in `.../wire/chat_spec.cr`,
  12 red first. The six `streaming/tests.rs` rows were already covered by
  `main_spec.cr`'s `StreamingEvent` cells; they pointed at a `spec/crig_spec.cr`
  the monolith split removed. The bucket falls 110 → 89. Next:
  `model/listing/tests` (13 rows).

- Phase 13 — **Anthropic's completion family** (42 rows), where the **document
  conversion was wrong in four places**. Upstream's rule: a file id is a `file`
  source; otherwise the media type decides — a **PDF may be sent inline *or by
  URL*** (the URL source is PDF-specific and carries no media-type field, so a
  url-backed document with no media type *is* a PDF), a plain-text document may
  only be inline string or base64 data, and a document with **neither** a media
  type nor a URL fails for want of one. The port refused every url-backed document
  ("Only base64 encoded data is supported for PDF documents"), so a **url-backed
  PDF — a capability upstream has — could not be sent at all**; it read a
  url-backed document with no media type as that same failure rather than as a
  PDF; it silently fell back to base64-PDF for a non-URL document with no media
  type instead of upstream's `Document media type is required`; and a plain-text
  URL named the PDF message. The branch mirrors upstream now, with
  `spec/crig/providers/anthropic/document_conversion_spec.cr` (7 cells, four red
  first). The rest maps: the version constants, the six enums, the four request
  types, the three streaming types and the thinking/redacted-thinking cells. The
  bucket falls 152 → 110. Next: `cohere/completion` (21 rows).

- Phase 13 — **Gemini's Interactions family** (87 rows), and **two live gaps** in
  the status vocabulary. The legacy request builder is whole — 65 source rows
  (`CreateInteractionRequest`, `GenerationConfig` with its `empty?`,
  `InteractionStatus`, `InteractionUsage`, the content/tool/result types, the three
  exchange helpers with `queries`/`urls`/`code_snippets`/`result_items`/`outputs`,
  the citation and annotation types, the streaming event vocabulary) — and its 15
  cells were already in `spec/crig/providers/gemini/main_spec.cr` under other
  names. What the pass found is `InteractionStatus`: the enum was missing
  `incomplete`, `budget_exceeded` and an unrecognized value (upstream preserves a
  status it does not name verbatim rather than refusing the reply), and
  `is_terminal` listed three terminal kinds where upstream's rule is **"anything
  but `in_progress`"** — so `requires_action`, which needs caller-supplied tool
  results rather than more polling, read as still running, and an unrecognized
  status would have spun a poll loop instead of stopping it. Both are fixed (the
  port reads every status and keeps an unknown one's own spelling on the way out),
  with a cell driving every status and the terminal rule, red first. The bucket
  falls 239 → 152. Next: `anthropic/completion` (28 + 11 streaming cells).

- Phase 13 — **Gemini's legacy completion surface, verified whole** (49 rows from
  the `in_progress` bucket). The 27 symbols of `providers/gemini/completion.rs`
  (the eight preview model ids, `Role`, `FinishReason`, `flatten_schema`,
  `AdditionalParameters` with its helpers, and the request/reply types), the 4 of
  `embedding.rs` and the 18 upstream completion cells all map onto
  `src/crig/providers/gemini/completion.cr`, `embedding.cr` and
  `spec/crig/providers/gemini/main_spec.cr`. The schema machinery matches upstream
  exactly: `flatten_schema` resolves a `$ref` by replacing the object (siblings
  dropped, as upstream drops them), accepts only `#/$defs/…` and
  `#/definitions/…`, and makes a non-object `$defs`, an unsupported form and a
  missing reference request failures. The bucket falls 288 → 239. Next: the
  family's `interactions_api/` rows (87 — the legacy request builder the port
  has, plus the wire Phase 9 owns).

- Phase 13 — **the last four groups, and the triage drain closes at 0.**
  `observe`'s three rows and the observation comparison are registered in Phase 12
  with the observation log (a fact states which effect it is about; a trace's
  completeness is counted against the sink's dropped facts, so both need the
  effect bus's ids). `test_utils`'s 28 rows are **unported by design** and are now
  recorded against the stand-in that replaces each one — `spec/support`'s
  `test_models.cr`, `wire_completion.cr`, `wire_embedding.cr`, `wire_stream.cr`,
  `wire_transport.cr`, `openai_chat_stream.cr` and the relay cells' local origin.
  The upstream test corpus's 14 are recorded in its adoption item:
  `pull_protocol`'s seven belong to the effect bus, `driver_adoption`'s three scan
  *upstream's* own source layout, `out_of_tree_decoder` exists for Rust's
  `Send + 'static` bound, and two of `websocket_off_runtime` are the
  scripted-session cells that landed in the previous commit. Ledger totals:
  **3,894 rows at the v0.42 baseline → 3,721 on the pinned tree, 1,293 markers →
  0.** Next: the 288-row `in_progress` bucket, one family at a time.

- Phase 13 — **the websocket script** (11 rows), and the **four bugs** compiling
  that path for the first time exposed. Upstream drives its Responses websocket
  session through `rig_http::ws_client::WebSocketConnection` (a crate outside the
  ledger's pinned scope), which is what lets its tests script a peer instead of
  running a server. The port's session was bound to `HTTP::WebSocket`, so its turn
  logic had **never been compiled** — only its parsers were tested. The seam
  landed as `WebSocketConnection` + an `HTTP::WebSocket` adapter +
  `ResponsesWebSocketSession.from_connection`, and the peer as
  `spec/support/websocket_script.cr`. Four bugs fell out: the turn was rebuilt
  with a `from_json` the type has no constructor for; `parse_server_event` and
  `terminal_response_result` were called as session methods when they are module
  functions; `wait_for_completed_response` passed a `ResponseChunk` where its
  helper takes the payload and never checked the chunk was terminal; and the
  session's peer channel had **capacity 0** — a rendezvous that deadlocks a
  synchronous peer inside the session's own `send`. Four cells now drive a real
  session without a socket. Ratchet 60 → 49. Next: `observe`, `model`, then
  `test_utils` (unported by design) to finish the drain.

- Phase 13 — **the small root files** (13 rows), and the gap among them:
  **`to_canonical_string`**. Upstream's `json_utils::to_canonical_string` is
  compact JSON with object keys in lexicographic order at every depth, and it
  exists so that identical content encodes to identical **bytes** however the
  objects were built. The port had no counterpart, and Crystal's `Hash` iterates
  in insertion order — so a request carrying the same parameters built in another
  order sent a different wire prefix, which is a permanent prompt-cache miss and
  an unreplayable recording. It landed with three cells (opposite insertion
  orders produce one string, keys sorted at every depth with array order
  retained, scalars and compactness untouched), red first. The rest maps: the
  media response constructors, `TranscriptionRequest::from_file` →
  `TranscriptionRequestBuilder#load_file`, the two `Normalize*Response` traits
  (Gemini-only upstream; the port states the normalization as its
  `generateContent` wires' decoders, as Phase 11 retired the media model traits),
  the sorted-map serde adapters (no map-typed field exists here; the sorting
  guarantee is `to_canonical_string`'s), and the two encode-failure cells
  (`EncodeError` collapses upstream's five constructors into two — no `From` in
  Crystal). Ratchet 73 → 60. Next: the websocket script helper.

- Phase 13 — **`operation`** (10 rows), and the one gap in them:
  `Embedded::over`. An embedding fold reads its provider and its **declared
  width** off the call it belongs to (upstream's `Embedded::over(documents,
  &call)`), so a reply is checked against the width the endpoint published rather
  than one a caller restates — the port had only the raw constructor, and both
  the embedding and image-embedding operations restated `call.wire.name` /
  `call.wire.capabilities` inline. `over` is that constructor now (red first:
  `spec/crig/operation/embedded_over_spec.cr`) and both sites use it. The rest
  maps: `Whole` (a whole-answer fold: no events, the end is the response),
  `Whole.stamping` → `Operation::Stamped` (stated over the `Stamp` trait rather
  than as upstream's `fn` pointer — a `Proc`-parameterised variant on a generic
  fold is the closure shape this compiler cannot take, as `Opened#with_frames`
  found), `Traced`, and the three reasoning-provenance cells. Ratchet 83 → 73.
  Next: the small root files, then the websocket script helper.

- Phase 13 — **`embeddings` and `vector_store`** (22 rows), the first group of the
  sweep to find **no behavioral gap**: the distance reductions (fixed 256-element
  chunks, left-to-right summation inside and across, cosine clamped before
  `acos`), the image helpers (magic-byte sniffing plus a URL-safe unpadded
  SHA-256 document id) and the in-memory store (best-embedding scoring, generated
  ids that never replace a stored document, a tie-keeping score cutoff) all
  already matched upstream — the rows were stale, and their cells had survived
  the monolith split under other names. The pass still strengthened one:
  `image_document`'s cell pinned only the *shape* of the identifier, and now pins
  the **whole string** for a PNG and for unknown bytes, computed independently of
  the port — two implementations that spell it differently would make the same
  image two documents, and two vector-store ids. Ratchet 96 → 83. Next: the
  `operation` group.
