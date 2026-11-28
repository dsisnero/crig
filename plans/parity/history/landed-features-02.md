# Landed feature history — part 2

**Status: archived snapshot (2026-11-28).** Historical figures and next steps
are preserved as recorded; resume only from [the live roadmap](../../parity.md).

- Phase 13 — **the corpus adoption and the release gate; the port closes** (8
  ledger rows, `8 → 0` `missing`; the phase and the v0.43.0 port close):
  `spec/crig/serve/pull_protocol_spec.cr` adopts seven `tests/pull_protocol.rs`
  cells in the port's direct-call model — nested patches and verdicts (the
  innermost answer is what the record holds), a nested denial and an invalid
  patch (the exchange is discarded), a suspended verdict (the record is written
  before it resolves; resuming delivers the replacement and abandoning the
  consumer leaves the record alone, unary and written-stream legs), a unary image
  surviving a stream projection and a layer's replacement, a ready-but-uncollected
  answer, the deferred sink (`the handler dropped its outcome sink without
  answering`, and a closed responder refusing a late resolution), and an
  exhausted non-fused stream (the truncation once, then `Stop`). That last cell
  **found a gap**: `LayerStream` ended silently where upstream reports
  `Err(stream_truncated())`, and could re-decide on a later read; it now runs the
  verdict on the truncation the observer folded, raises it once and marks itself
  ended (upstream's `.fuse()`). `tests/websocket_off_runtime.rs`'s remaining
  cancelled-read cell is an `intentional_divergence` — Crystal has no future to
  drop — with the property stated where the port can hold it (the session's peer
  channel buffers a frame that arrives with no read pending; pinned in
  `websocket_script_spec.cr`). Release: `shard.yml` bumps to `0.43.0`, the
  changelog records the port, `scripts/ensure_parity_plan.sh` validates all three
  manifests (3,721 / 2,467 / 1,254) and
  `scripts/verify_parity_adversarial.sh` passes `crystal spec` (4,165 examples)
  against `cargo test -p rig-core` at the pinned commit.
- Phase 9 — **the OpenAI route-dispatching wire and the dialect hooks** (25
  ledger rows, `33 → 8` `missing`; the phase closes): `wire/route/open_ai_wire.cr`
  is one completion wire over the chat/Responses choice — the route is the
  configuration's override, else the dialect's `model_route` hook, else its
  static default, and `with_strict_tools` reaches both routes while
  `with_tool_result_array_content`/`with_prompt_caching` no-op on Responses and
  `with_tool`/`with_tools`/the instruction placement no-op on chat;
  `open_ai_event.cr` is the union event; `open_ai_decoder.cr` is the adapter that
  narrows a union event to the route's state machine (both routes already decode
  into the same `Out`, so a cross-route event answers `Flow::More` without
  writing — upstream's rule, stated in the port's type system).
  `wire/dialect_hooks.cr` adds `DialectHooks` to `Quirks#hooks`
  (`default_endpoint`, `model_route`, `CompletionEnvelope` over (config, request,
  authenticated headers), `ModalityEnvelope` over (config, finished request));
  `OpenAIConfig#completion` returns the route-dispatching wire,
  `#completion_headers` applies the completion envelope in both encoders and
  `#apply_modality_envelope` in all seven modality wires. Copilot's dialect
  registers all four hooks (`Dialects::COPILOT_HOOKS`, with
  `Copilot.routes_through_responses` shared by the hook and `codex_model?`), so
  its editor envelope, per-model route and token-derived host are the dialect's
  rather than its client's. One mechanism divergence is on record: a hook
  mutates the request's `HTTP::Headers` (after the shared authentication step)
  instead of returning upstream's request builder, and a header the map refuses
  becomes an `EncodeError` where upstream returns the builder error. Coverage:
  `spec/crig/providers/openai/wire/route_spec.cr` (13 cells: upstream's ten
  `wire/route/tests.rs` cells plus route selection, storage and the modality
  envelope) and `route_decoder_spec.cr` (6).
- Phase 8 — **`Model#caching(&book)` and the `CachedContentClient` retirement**
  (2 ledger rows, `55 → 53` `missing`; the phase closes): the same wire over
  `Caching::Transport(T)`, carrying the model's transport, the wire's provider
  configuration, the book and the wire's `thought_replay` — so a `CurrentTurn`
  wire lets the book roll only on the user's own text, the rule its encoder
  already applies. Upstream's `T: Transport<GenerateContent>` bound is the
  call's in the port. The port-only `cachedContents` client (112 lines) and
  `Client#cached_content_client` are gone: `Client#cached_contents` is the one
  cache surface, and the 14 lifecycle cells that pinned the client now pin its
  verbs through the wire, with every asserted value unchanged (paths, `?key=`,
  the validated handle, `updateMask`, the percent-encoded cursor, the delete
  acknowledgement, 403/404 triage). Coverage:
  `spec/crig/providers/gemini/caching/model_caching_spec.cr` (4 cells); the
  caching cells' harness moved to `spec/support/gemini_caching_harness.cr`.
- Phase 9 — **Gemini's GenerateContent wire** (8 ledger rows, `56 → 55`
  `missing`): `Wire::GenerateContent` (`describe` names `gcp.gemini` and both
  span names, `encode` builds the ported body and addresses `:generateContent`
  or `:streamGenerateContent?alt=sse` with the credential in the query, applying
  the cache handle and the thought replay) and `GenerateContentDecoder`
  (`classify` through the shared marker classifier, `decode` with the held
  finish reason and upstream's part merging, `eof` with the truncation and
  empty-reply endings), plus the projection and `with_analysis_only`. The
  completion model now drives the wire, and `to_completion_response`,
  `parse_streaming_choices`, `StreamGenerateContentResponse` and `PartialUsage`
  are deleted with it. Coverage:
  `spec/crig/providers/gemini/wire/{generate_content_spec,generate_content_decoder_spec,generate_content_projection_spec,generate_content_frame_spec}.cr`
  (9 + 30 + 5 + 4 cells). It unblocks Phase 8's two deferred items.
- Phase 9 — **the generate-content decoder's classification** (half of the one
  `missing` Gemini row). `Crig::Providers::Gemini::Wire::GenerateContentFrame`
  answers what a frame is — a **chunk** on any of `candidates`/`usageMetadata`/
  `promptFeedback`/`error`, **metadata** when only `responseId` is present,
  **unmodeled** for other valid JSON, **corrupt** for broken JSON — which is what
  upstream's `GenerateContentDecoder::classify` opens with and what the unary reply
  and the SSE stream share. Cells:
  `spec/crig/providers/gemini/wire/generate_content_frame_spec.cr` (4). The row
  stays `missing` with the remaining halves named in its note: the part merging
  (the merge rule, `GenerateContentFrame.merge`, now landed: consecutive same-kind
  parts append, a signed open run ends, empty unsigned text says nothing) and
  `eof()` — all
  from existing helpers, so still a move, not new logic. **The held finish reason
  landed with it**: `GenerateContentFrame.held?` says STOP, a token ceiling and
  "no reason yet" are held (a hosted-tool round can send an intermediate finish)
  while every other reason ends the reply at once.

- The ledger — **four rows classified, no behavior written** (the honest disposition
  for upstream's own test infrastructure). `driver_adoption.rs`'s three cells test
  the **workspace's source-scanning guards** (`declares_module`,
  `is_test_only_module`, and the relation between `is_policy_home` and
  `is_serde_wall_target`): they police the Rust tree's module layout and its
  raw-parse allowlist, neither of which Crystal has, so they are recorded as
  divergences with that reason rather than ported or left `missing`.
  `out_of_tree_decoder.rs`'s `the_stream_of_an_out_of_tree_wire_is_send_and_static`
  is `partial`: a `Send + 'static` bound is a Rust type-system device; the port's
  decoder contract is structural and its fibers/iterators are not moved between
  threads, so an out-of-tree decoder composes as upstream's does with no bound to
  port.

- The wire layer — **the redaction cell** (1 ledger row):
  `wire/secret/tests.rs::gemini_encoded_debug_redacts_query_without_removing_authentication`
  is ported over the Gemini wire the port actually has (its embedding wire
  authenticates with the same `?key=` the generate-content family uses), asserting
  the credential is on the request where the transport sends it while neither
  `inspect` nor `to_s` renders it — and both still show the method and the path.
  Coverage: `spec/crig/wire/encoded_spec.cr`. It is the last small row before
  Phase 9's two large wire slices.

- Phase 12 — **the inline-execution isolation seam** (1 ledger row, the gap the
  previous slice registered). `ToolDyn#execute` is now the wrapper upstream's
  `Tool::execute` is: it runs the tool against its own dispatch context
  (`ToolContext#for_dispatch`) and accepts the result into the caller's context
  only when the execution finishes. Implementations override
  `execute_in_context` instead (the only one today is `DynamicTool`), so the rule
  holds for every tool rather than one. A raising tool now consumes no inbound
  value, keeps the caller's prior result and keeps its scope — which is what
  `cancelling_inline_execution_preserves_the_callers_context` protects, ported
  with the divergence stated (no future to drop mid-call; the cell states the rule
  the drop guards). Coverage: `spec/crig/tool/context_scope_spec.cr`
  (4 cells), with the tool and serve suites re-run green.

- Phase 12's last small rows — **the scope cell, and an isolation gap it exposed**
  (1 ledger row; one gap registered). Porting
  `tool/context/tests.rs::the_scope_is_not_data` surfaced a missing behavior:
  `ToolContext` had no data-only equality, so two contexts differing only by a
  runtime handle compared unequal, where upstream's derived `PartialEq` compares
  the data. `ToolContext#==`/`#hash` now do that, and the cell also pins the
  durable snapshot's silence about scopes, a nested dispatch keeping them, and
  `clear_scope`. **Registered, not waved through**: upstream runs an inline
  execution against its own dispatch context and accepts the result explicitly, so
  a tool that gives up mid-call leaves the caller's inbound values, prior result
  and scope untouched — this port hands `ToolDyn#execute` the caller's context, so
  a failing tool's writes survive. The work item (Phase 12, `DynamicTool#execute`
  and the other `ToolDyn` implementations) is recorded in `plans/v43.md`, and the
  new spec keeps the accepted-result half that does hold. Coverage:
  `spec/crig/tool/context_scope_spec.cr`.

- Phase 9 — **the legacy Gemini embedding model retired** (the duplicate the
  review named, so the port has one implementation of `batchEmbedContents`
  again). `Gemini::EmbeddingModel` is now a thin wrapper over
  `Wire::Embeddings`: `embed_texts` drives the wire's model, the width table and
  the `768` fallback live in one place, and the hand-rolled request body, its
  `EmbedContentRequest`/`EmbeddingContent`/`EmbeddingContentPart` types and the
  unused `TaskType` are gone. Two behavior changes, both *toward* upstream: the
  batch asks for `output_dimensionality` (upstream's recorded spelling, not the
  legacy camelCase) and sends no `taskType`; failures now surface as the unified
  `ProviderError` the wire raises rather than `Embeddings::EmbeddingError`. The
  client's own doors (`embedding_model`, `embedding_model_with_ndims`, required by
  `Crig::EmbeddingsClient`) stay and return the thin model, so
  `EmbeddingsBuilder`/vector stores are unaffected. The duplicate-sweep ratchet's
  `gemini:batchEmbedContents` entry is gone with it — the allowlist is now empty.

- The port — **the duplicate sweep** (no ledger row; process plus one ratchet
  spec). The Gemini embedding slice landed a second implementation beside a
  legacy client doing the same call, so the guard is now three-part:
  `spec/crig/duplicate_sweep_spec.cr` ratchets the two shapes that can be seen
  mechanically — **a provider wire nothing builds** (a wire landed with no door)
  and **one RPC action served twice by one provider** (`gemini:batchEmbedContents`
  is the one open entry, naming its retirement; `gemini:generateContent` is
  allowlisted as shared, being three different operations over one endpoint) —
  and `docs/resuming.md` gained **step 0: sweep before you write** (read every
  `crystal_refs` file, grep the endpoint action and type name, `chiasmus_search`
  before naming something new, `chiasmus_graph` dead-code after landing, and the
  rule that a second path is never left behind). `AGENTS.md`'s definition of done
  and the `porting-to-crystal` skill carry the same rule, so a session that does
  not read the plan still meets it. The sweeps cannot see a wire that is *built*
  but reachable only from specs — that is what the chiasmus dead-code pass is for,
  and the sweep spec says so.
