# Landed feature history — part 3

**Status: archived snapshot (2026-11-28).** Historical figures and next steps
are preserved as recorded; resume only from [the live roadmap](../../parity.md).

- Phase 9 — **the review of the Gemini embedding slice, and its fixes** (1 ledger
  row: `client/gemini.rs::func::embedding`). A `chiasmus` review
  (`chiasmus_review` → `chiasmus_graph` → `chiasmus_search` →
  `chiasmus_formalize`/`chiasmus_verify`) found three things, two of them real:

  1. **HIGH — dead code / duplicate implementation.** `chiasmus_graph`'s
     `dead-code` pass listed `describe`/`encode`/`decoder`/`classify`/`decode`
     from the new wire: nothing in production built it, because the legacy
     `Gemini::EmbeddingModel` still hand-rolled the same `batchEmbedContents`
     body (and `chiasmus_search` ranked the two implementations side by side).
     **Fixed** by landing the upstream door the wire was missing —
     `Client#embedding(model, ndims)`, returning
     `Driver::Model(Wire::Embeddings, HttpTransport(Native))` — which also closes
     a `missing` client row. The legacy model's *retirement* stays registered:
     it still serves `embedding_model`, and the two error surfaces differ
     (`EmbeddingError` vs the wire's truncated reply), so it is its own slice.
  2. **MEDIUM — duplicate coverage.** The upstream cell
     `test_embedding_values_deserializes_without_empty_values_field` was already
     ported on 2026-09-30 (`88a35a1`,
     `spec/crig/providers/gemini/embedding_values_spec.cr`, row `ported`), and the
     new spec repeated it. **Fixed** by deleting the repeat and pointing the new
     spec's header at the existing one.
  3. **INFO — boundary, parity.** `chiasmus_verify` (Z3, `boundary-condition`)
     returned `sat` with `caller = 0`: a caller-named width of `0` reaches the
     provider as `output_dimensionality: 0`. Upstream's `ndims.or_else(…)` keeps
     `Some(0)` too, so this is parity rather than a port bug; nothing changed, and
     a caller is expected to pass a positive width.

  The same review, re-run through the **chiasmus MCP tool** over the whole
  session's source diff (24 files, 218 functions, 529 call edges), reports:
  **no call cycles**, **no layer violations**, no surprising edges beyond
  `Driver::Model#perform`'s expected fan-in (it is the second hub at degree 36,
  with `embed_texts` — the legacy duplicate — third at 31), and two **UNSAT**
  formal checks: `Reply#consume`'s scope always ends closed (return, raise or
  break), and no step after a local wire's `End` is ever decoded. The one thing
  that fan-in demands is evidence for the `perform` edit (`payload` path computed
  only for `Wire::Encoded`): the path is read only by `call_routed` (listing),
  which is always an HTTP wire, and the full suite — every provider wire plus the
  cassette replay cells — was green with it.

- Phase 9 — **Gemini's embedding wire** (7 ledger rows), the first Phase 9 slice,
  red first. `Crig::Providers::Gemini::Wire::Embeddings` is
  `POST /v1beta/models/{model}:batchEmbedContents?key=…`: every document carries
  `output_dimensionality`, so the wire resolves the width itself — the caller's,
  else the model's published 3072/768, else 768 for a model this build has never
  heard of (`MODEL_DEFAULT_NDIMS`, which the legacy client model now delegates
  to). `EmbeddingsDecoder` classifies on the `embeddings` marker and writes each
  vector with no document, because the fold pairs the batch back on by position;
  Gemini supplies no usage and no identity, so the driver attaches the raw body.
  `GeminiConfig#embedding(model, ndims)` is the door, as upstream's is. Coverage:
  `spec/crig/providers/gemini/wire/embeddings_spec.cr` (8 cells: a `values`-less
  vector, the published widths, the default/override/unknown-model resolution, the
  descriptor, the recorded batch body, the folded order, and a reply with no
  embeddings as truncated).

- Phase 12 — **the local wire** (6 ledger rows), the phase's last item, red first.
  `Crig::Driver::Local(Operation)` is the pass-through wire: the payload is the
  request, each frame is one `Step` (an event the runtime built, an unmodeled
  payload, or its end), and the transport is the runtime — so a host can serve an
  in-process model without HTTP. `with_capabilities`/`with_id` copy through `dup`
  so a subclass keeps the operation it names, and `describe`/`encode`/`decoder`
  are stated once. **One class per operation**: Crystal resolves an operation's
  parts through a type parameter, so the class is generic, but a wire is reached
  through `W::Op` and a generic cannot alias its own parameter, so each operation
  states a four-line subclass — and the `local_wire` macro writes the in-tree
  free-emit ones (Embedding, Rerank, Transcription, ImageGeneration,
  ImageEmbedding, AudioGeneration, ModelListing, Verify, ContextCache). A
  completion is absent, as upstream refuses it at the type level. Two things the
  port had to state: `Step`'s `Event`/`End` are type parameters (a method
  signature resolves `Operation::Event`, an instance variable's type does not), and
  the driver computes a request path only for an `Encoded` payload. The upstream
  `Guarded` cell now runs over the real wire (and covers the erased handle), which
  retired the hand-written stand-in. Coverage: `spec/crig/driver/local_wire_spec.cr`
  (6 cells) and `spec/crig/driver/validation_spec.cr`.

- Phase 12 — **the effect family behavior** (9 ledger rows), the last code this
  phase owned. `src/crig/effect/family.cr` names the seven families as modules
  over the values that already landed: each answers its `EffectFamily` and the
  pair upstream's `Family` trait declares — `wrap` moves a typed request onto the
  wire, `unwrap` reads the typed answer back out — with `mismatch_report` giving
  upstream's `expected a <family> outcome, the handler answered <family>` as an
  internal failure. `CustomEffect` is the marker a host includes, stating its
  label, its answer decode and its wire form as class methods and a serializer
  (Crystal has neither associated types nor abstract class-level methods); a
  request that cannot serialize is refused at `wrap` with a request-kind report
  naming the label, before any handler or log sees it. `ToolCallRequest` carries
  the name and raw arguments with upstream's two-field wire form, and `Dynamic`
  states "no one family" as `nil`. The three Rust traits (`Family`, `Sealed`,
  `Served`) are `partial` — the device spelled a Crystal way — with their
  behavior here. Coverage:
  `spec/crig/effect/family_spec.cr` (6 cells).

- Phase 12 — **the recorder** (2 ledger rows): `Crig::Serve::Recorder` with
  upstream's method set and `Origin` beside it — the dispatch a nested call came
  from and the stable scope label. The optional half is defaulted the way upstream
  defaults it (`adapter_context`, delivery tracking, `stream_error`), so a recorder
  overrides only what it records. **No implementation ships**, per the packaging
  decision: upstream's two live in `rig-agent`'s bus and `rig-cassette`'s effect
  log. `spec/support/journal_recorder.cr` proves the interface writes the port's
  wire form (`EffectRecord`: key, patched effect, answer, kept transcript, parent,
  scope, published tool output), with `spec/crig/serve/recorder_spec.cr`'s 6 cells
  covering begin→resolve, a kept stream, a patch and a discard, origin/tool output,
  `Origin.default` equality, and the defaulted optional half.

- Phase 12 — **`ensure` as the port's `Drop`** (no ledger row for the mechanism;
  three rows reclassified). `Reply#consume` runs a consuming block and
  closes the reply from `ensure`, so a consumer that returns early, breaks or
  raises ends the writer and records exactly one cancellation — proven by cells
  that raise inside the scope; `Serve.answer(resolver)` abandons a responder whose
  block ends without answering, leaving the reader the established failure. The
  family rows were re-read the same way: `CustomEffect` is now a **generic module**
  (`include CustomEffect(Answer)` extends the class with a typed `decode_answer`,
  and an unstated `self.kind` raises `NotImplementedError` naming the class), and
  `Family`/`Sealed`/`Served` moved from `intentional_divergence` to **`partial`**
  — every behavior they declare is expressible, so they are a device spelled a
  Crystal way, not a gap.

- Phase 12 — **the two dropped-serving cells** (2 ledger rows, characterization):
  `spec/crig/serve/dropped_serving_spec.cr` states what a serving dropped before it
  answers leaves behind — the responder learns nobody waits (`Resolver#closed?`, a
  late `resolve` is `SinkClosed`), the record holds one cancellation and no second
  resolution — and that a layered record resolves exactly once, even when the
  consumer walks away after the fold. Upstream polls a pending future, watches it
  stay pending and drops it; this port answers a `Reply` directly, so each cell
  names that divergence and states the drop explicitly (`Observed#abandon`,
  `Answer#close`, `Reply#close`).

- Phase 12 — **the completion writer** (8 ledger rows), and with it the last piece
  of the serve runtime that *produces* a stream rather than relaying one.
  `Crig::Serve::StreamWriter` writes text, reasoning, whole tool calls and an
  in-band error part by part; `Reply.written` runs the writing block on a fiber
  over an unbuffered `Channel`, which is upstream's co-polled future beside a
  zero-capacity channel, so the consumer's pull paces the writer, `finish` sends
  the folded response last, and the reply ends when the block returns rather than
  when its final item arrives. **Two divergences, both on record**: a consumer
  that stops pulling ends the writer through `Reply#close` (there is no `Drop`),
  and `is_closed` is `closed?` because ameba's predicate rule refuses the prefix.
  `serve_inline`/`serve_inline_with` landed with it — the packaging note that they
  needed a bus was wrong; they build a dispatch (id zero, no stream verdict),
  attach the scopes, ask the erased handler and fold the reply. Red first:
  `spec/crig/serve/writer_spec.cr` (6 cells: the relayed request id and document,
  truncation, a backpressured writer's unpulled final, the writing side outliving
  its final, the parts a writer folds, an in-band error) and
  `spec/crig/serve/serve_inline_spec.cr` (5 cells: a unary answer, the dispatch it
  builds, attached scopes, a streamed reply folded, a layer's denial).

- Phase 12 — **the packaging decisions** (a writing slice; ten ledger rows moved
  from `missing` to `intentional_divergence`, one stale `partial` was re-pointed
  as `ported`, and every Phase 12 row's note now says where its behavior stands).
  The dated section in `plans/v43.md` decides,
  once: no upstream crate becomes a Crystal shard (the namespaces already exist);
  the **completion writer** and the **recorder interface** ship in slices 1 and 2;
  the **effect log's production half**, **`rig-ecs`/bedrock** and the **local
  wire** do not, because their producers are runtimes this port does not have
  (`rig-agent`'s bus, Bevy, the AWS SDK). It also corrects two notes: the
  `serve_inline` helpers need **no** bus (upstream builds a dispatch with id 0
  and folds the reply), and `Reply#into_stream` never needed the writer. The Rust
  family markers (`Family`/`Sealed`/`Served`) are recorded as divergences with
  their behavior assigned to `src/crig/effect/family.cr`. **The stale row was
  `serve/handler.rs::struct::Dispatch`**, whose note still said the runtime scopes
  were a decision: they landed as `Tool::Scopes` over `ScopeBox`/`ScopeOf(V)`, so
  the row is `ported` with `spec/crig/serve/scopes_spec.cr`. No behavior changed
  (three module comments that still described the missing runtime were
  corrected), so the gates are unchanged: 503 linted files, 4,006 examples, 3,721
  ledger items (3,373 / 92 / 80 / 176), no ratchet moved.

- Phase 12 — **the deferred answer** (6 ledger rows), the phase's last registered
  blocker and the one it called a decision: upstream hands an answer to a pending
  handler through a `oneshot` channel, and Crystal has none. What landed is the
  half that is real — `Serve.deferred` answers a `{Resolver, Answer}` pair, the
  responder writes once and the holder reads once, `Resolver#resolve` consumes the
  responder so a second answer raises `SinkClosed`, `closed?` reads whether the
  receiving side gave up, and a responder that vanishes (`abandon`, with the GC
  finalizer as the best-effort `Drop`) leaves the reader the established "dropped
  its outcome sink without answering" failure rather than an empty answer. **The
  awaiting half is not a gap but the divergence already on record**: `HandlerFuture`
  is a boxed future and a synchronous `serve` has nothing to suspend, so a handler
  that cannot answer within its call is driven by its host instead. Coverage:
  `spec/crig/serve/deferred_spec.cr` (5 cells), red first — the first one caught
  that a Crystal resolver has to enforce "consumed" itself, because a Rust
  `resolve(self)` moves the sender and a Crystal object outlives its call.
