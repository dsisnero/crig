# v0.44 session notes — part 5

**Status: archived snapshot (2026-11-28).** Historical figures and next steps
are preserved as recorded; resume only from [the live roadmap](../../parity.md).

- **Phase 5, slice 7** (2026-11-24) — **Gemini's Interactions document**:
  `src/crig/providers/gemini/interactions_api/interactions_document.cr` is
  `InteractionsDocument`, the interaction resource a stream of Interactions
  events adds up to (upstream `interactions_api/streaming/document.rs`), its
  `steps` included — the part `interaction.completed` leaves out. A lifecycle
  event sets the resource's fields (a non-null value replaces, `null` only fills
  an absent one, an empty `steps` states nothing); `step.start` states a step; a
  `step.delta` opens the step its kind implies when no start did, extends a model
  output's last text item for `text`/`text_annotation_delta` and appends any other
  content delta as an item, extends a thought's last summary text, accumulates
  `arguments_delta` fragments (parsed into the call's `arguments` at `step.stop`),
  and merges anything else; the steps a completed interaction states win, a whole
  frame is the document as sent, and a reply that stated none is `null`. Two
  pieces came with it: **`InteractionsFrame.route`** is the frame vocabulary by
  **shape alone** — what the document reads, as upstream's never-decoding
  classifier does, so a delta kind the wire's typed vocabulary has not modeled
  (`text_annotation_delta`, Phase 9) is still recorded — and the decoder's
  interim `{usage, interaction, model_version}` record
  (`Interactions::Streaming::StreamingCompletionResponse`, a v0.43 leftover with
  no v0.44 counterpart) is **retired** for `Interaction#token_usage`, with both
  Interactions wires naming the document as their `reassembler`. Cells:
  `spec/crig/providers/gemini/interactions_api/interactions_document_spec.cr`
  (8 — the six upstream `document/tests.rs` cells, the streamed annotations the
  typed vocabulary cannot yet fold, and the streamed reply's `raw` through the
  wire equalling the unary reply's), with `interactions_decoder_spec.cr`'s
  document cell moved off the retired envelope. 8 ledger rows drained, ceiling
  889 → 881.

- **Phase 5, slice 8** (2026-11-24) — **Gemini's GenerateContent document**:
  `src/crig/providers/gemini/wire/generate_content_document.cr` is
  `GenerateContentDocument`, the `generateContent` body a stream of chunks adds
  up to (upstream `providers/gemini/streaming/document.rs`), shared by the REST,
  Vertex AI and gRPC wires. Candidates are kept by their index; their parts
  append, and a text part continues the text part before it while `thought`
  stays the same (its text appends, a signature joins it unless both carry one,
  its other fields replace); an empty text part with no signature carries
  nothing; a part holding only a signature joins the part before it or waits for
  the next one; `citationMetadata.citationSources` append, `promptFeedback` keeps
  its first value, and every other field keeps its last non-null one, a `null`
  only filling an absent field. It reads the frame by the wire's own vocabulary
  (`GenerateContentFrame.route`, returning the chunk as the provider stated it,
  as upstream's `GenerateContentChunk` is verbatim), so a part the typed body
  does not model is still recorded; `merge_part` lands beside it as upstream's
  joining rule. The decoder's interim record
  (`Gemini::Streaming::StreamingCompletionResponse`, a v0.43 leftover with no
  v0.44 counterpart) is **retired**: `eof` builds its `Finish` from the fields it
  kept, and the wire names the document as its `reassembler`. Cells:
  `spec/crig/providers/gemini/wire/generate_content_document_spec.cr` (9 — the
  eight upstream `document/tests.rs` cells and the streamed reply's `raw`
  through the wire equalling the unary reply's), with `usage_metadata_spec.cr`'s
  streamed cell and `decoded_identity_spec.cr`'s document cell moved off the
  retired record to the rebuilt body. 13 ledger rows drained, ceiling 881 → 868.

- **Phase 5, slice 9** (2026-11-25) — **the OpenAI Chat document**, the last
  family: `src/crig/providers/openai/wire/chat/document.cr` is `ChatDocument`, the
  `chat.completion` body a stream of chunks adds up to (upstream
  `openai/wire/chat/document.rs`), on every Chat dialect. Each choice's `delta`
  folds into its `message`: text fields append, tool calls merge by `index` with
  their `arguments` appended (a new id under a held index starts a call once that
  one is whole or the fragment names a tool; an index-less fragment joins the call
  stating its id, or continues the latest while it is opaque, incomplete or brings
  nothing new), `reasoning_details` merge as the decoder merges them (a text or
  summary continues the detail of its type and index), list fields append, and
  every other field keeps its last non-null value while a field that only ever
  arrived as `null` stays `null`. A whole `chat.completion` frame replaces its
  choices' messages, `object` is restated as the unary tag, `[DONE]`, the error
  envelope and unmodeled frames add nothing, and a bare-string reply has no
  document. It routes by shape alone (`ChatFrameShape.route`, the dialect's quirks
  deciding), as upstream's classifier never decodes a frame. That decoder's
  interim record (`Chat::StreamingCompletionResponse`, a v0.43 leftover with no
  v0.44 counterpart) is **retired**: `end_reply` builds its `Finish` from its own
  fields through the dialect's usage quirk. Cells:
  `spec/crig/providers/openai/wire/chat/document_spec.cr` (15 — the fourteen
  upstream `document/tests.rs` cells and the streamed reply's `raw` through the
  wire equalling the unary reply's), with the retired terminal-record spec
  re-pointed at the rebuilt body (`chat_streamed_document_spec.cr`, through
  `chat_stream`), the cassette parity cells, the thirteen per-provider
  "terminal record" cells and `doubleword_usage_spec.cr`'s streamed cell moved
  with them. 15 ledger rows drained, ceiling 868 → 853. With it, every in-tree
  Chat dialect streams the body it would have answered unary, and only Cohere's
  router is left of upstream's document set.

- **Phase 5, slice 10** (2026-11-25) — **Cohere's router**, the last document:
  `src/crig/providers/cohere/wire/routed_document.cr` is `RoutedDocument`
  (upstream `cohere/wire/document.rs`), which hands each frame to the reassembler
  of the API whose shape it has and answers with the native API's once a native
  frame arrived. `src/crig/providers/cohere/wire/frame_shape.cr` is the shape door
  (`FrameShape.of`, upstream `cohere/wire.rs::shape`): a `type` string or a
  `message` object is native, `choices` (and anything that is no JSON object) is
  Compatibility, and `{"id":…, "message":"…"}` is Cohere's error body, which
  neither reassembler takes. The Cohere chat wire names the router over the native
  `ChatDocument` and the OpenAI Chat `ChatDocument`. Cells:
  `spec/crig/providers/cohere/wire/routed_document_spec.cr` (4 — a native stream
  rebuilt, a Compatibility stream rebuilt as the `chat.completion` body, the
  native document winning once a native frame arrived, and the error
  body/sentinel/empty stream recording nothing). 1 ledger row drained, ceiling
  853 → 852. **Every document upstream has is now rebuilt in the port**, and the
  phase turns to its second half: the one `raw` shape, `test_utils/raw_parity`,
  the serde wall and the driver's one-step fold.

- **Phase 5, slice 11** (2026-11-25) — **the one `raw` shape, and
  `test_utils/raw_parity`**: `spec/support/raw_parity.cr` is the whole-document
  harness (upstream `test_utils/raw_parity.rs`) — `comparable` drops the empties,
  the minted keys at any depth and each recorded JSON pointer; `raw_pair` drives
  one wire over the unary body one recording states and the frames another states
  (framed by the recording's content type through
  `Crig::HttpClient::Framing#split`, read through the port's `Crig::Cassette`
  instead of upstream's hand-rolled YAML reader); `assert_parity` compares them.
  `spec/crig/raw_parity_spec.cr` ports upstream's table: **92 recorded pairs, one
  cell each**, across OpenAI Chat and Responses, OpenRouter, Perplexity, DeepSeek,
  Doubleword, llama.cpp, Groq, Mistral, Venice, xAI, Anthropic, Gemini and
  Ollama's native route, plus the Gemini Interactions pair in the recorded event
  grammar and the corpus walk that fails when a turn was answered both ways with
  no row. Five pairs whose wire the port does not serve yet are registered with
  their phase (Cohere's Compatibility route, Ollama as an OpenAI-shaped selection,
  Copilot's wire) and bedrock's pair is `CHECKED_ELSEWHERE`. One real bug came out
  of it: xAI streams `response.reasoning_summary_text.done`, which states `text`
  where the port's chunk type required `delta`, so `SummaryTextDoneChunk` now
  names that shape. 7 ledger rows drained, ceiling 852 → 845.

- **Phase 5, slice 12** (2026-11-25) — **the nine streamed-extras parity cells**:
  each folds one turn both ways — its recorded unary reply and its recorded event
  stream — and asserts the two replies' typed extras are equal (DeepSeek's cache
  counters, Groq's `x_groq` and timings, llama.cpp's timing counts, Mistral's
  details, Venice's cost, OpenRouter's provider/cost/native reason, Perplexity's
  eighteen citations, OpenAI's route-keyed fingerprint and token details, and
  xAI's built pair). The harness gained upstream `test_utils/provider_extensions`'
  stream helpers (`extension_recorded_stream`, `extension_reply`,
  `extension_streamed_reply`, `extension_chat_stream`). **Two bugs fell out, both
  invisible to document parity** because it builds the route wire's inner wires
  directly: `OpenAiWire` — the route-dispatching wire, upstream's
  `OpenAiReassembler` — named `Unreassembled`, so every reply folded through
  `OpenAIConfig#completion` (the provider clients' path) carried no document at
  all; and `Streamed#current_reply` never carried `Reply#api`, so a streamed
  reply had no route and route-keyed extras read the wrong half. Both fixed here.
  9 ledger rows drained, ceiling 845 → 836.

- **Phase 5, slice 13** (2026-11-25) — **the driver's one-step fold**: the interim
  decoder-record channel is retired (`Wire::Out#raw` and `Wire::Shared#raw` are
  deleted; `Driver.settle` records the reply it is handed; `WireStreamed`'s
  document is one rule — the transport's body, else the wire's reassembler), and
  the document is recorded when the reply **ends** (`Streamed#capture_document` on
  the finished, cut and failed paths), which is upstream's one EOF rule: a stream
  the caller stopped polling carries none, a cut one carries what arrived. Cells:
  `spec/crig/driver/streamed_document_spec.cr` (2, over an echo wire whose
  reassembler stands in for upstream's `EchoDocument`), with the four cells that
  pinned the retired channel re-pointed. One finding: the JEV wire's cell drove a
  whole-body reply through a transport that stated no document — a real HTTP reply
  always states its body. 2 ledger rows drained, ceiling 836 → 834;
  `a_malformed_tool_input_is_kept_with_its_raw_text` is re-registered in Phase 6,
  which owns `ToolFunction#invalid_arguments`.

- **Phase 5, slice 14** (2026-11-25) — **the serde wall**:
  `spec/support/serde_wall.cr`, `spec/crig/serde_wall_spec.cr` and
  `spec/serde_policy_allowlist.txt` guard raw and typed JSON reads in streaming,
  decoder, classifier, frame-shape and projection modules plus helpers naming
  the wire machinery. Seven cells cover scan floors, unlisted/partly listed
  reads, typed reads and one-line bodies, malformed justifications and stale
  entries; 128 justified patterns cover the shipped sites. The draft's silent
  read-error skip, missing stale assertion and unscanned typed reads are fixed.
  Three scanner rows moved divergence → ported; five remaining triage/WARN guard
  rows moved divergence → missing, with their work registered in Phase 5.
  Four Rust-specific module/cfg scanner cells remain documented divergences.
  The current ledger totals are **3,057 ported / 170 intentional divergences /
  839 missing** over 4,066 rows (older summary totals had lagged by 55 ported
  rows); the untriaged-marker ceiling stays **834** because the five restored
  work items have already been triaged. The four gates passed: format, lint
  (603 files), test (4,742 examples), inventory (4,066 rows). Loopback fixture
  servers require a test run outside the restricted sandbox.

- **Phase 5, slice 15** (2026-11-25) — **the triage/WARN guards**:
  `spec/support/driver_adoption.cr` and nine specs in
  `spec/crig/driver_adoption_spec.cr` port the five remaining source-guard rows.
  The walk reuses `SerdeWall.shipped_sources`; the triage guard recognizes wire
  event constructors, enum variants and kind decisions on typed/classified
  values. Classifier exemptions do not exempt raw reads, and foreign adapters
  inherit no basename exemption. The WARN guard checks whole syntax trees,
  including interpolation, named fields, multiline blocks and percent-p
  formatting; inspection and JSON dumps fail, kind/class inspection stays
  structural. Crystal's public syntax parser handles comments and literal
  delimiters; a conservative fallback rejects generated WARN bodies or triage
  sites hidden in macro literals. This is a source tripwire, without typechecking
  or macro expansion. The macro-hiding regression was red before its fix.
  No production code changed. Five rows drained, missing 839 → 834; the
  untriaged-marker ceiling stays 834 because all five were already triaged.
  Four gates passed (603 linted files, 4,751 examples, 4,066 inventory rows);
  `crystal build --no-codegen src/crig.cr` passed too.
