# Landed feature history — part 4

**Status: archived snapshot (2026-11-28).** Historical figures and next steps
are preserved as recorded; resume only from [the live roadmap](../../parity.md).

- Phase 12 — **the observation publication** (no ledger row moved; a behavior
  tightened and two stale notes retired): an *observed* send now publishes instead
  of also being kept as a value. The transport opens the attempt from the exchange's
  context, the reply's status and the projector's facts ride its sink into the
  observation log, and the driver closes it with the ending — so the log is the
  record, as upstream's bus publication makes it. `ObservingTransport#attempts`
  therefore holds only the sends *nobody* observes, and one send is never described
  twice; the cells pin the five facts of a unary observed call in order under one
  operation and one attempt, that a published send leaves nothing behind, that an
  unobserved send publishes nothing, and that `Action::Adapter` round-trips on the
  wire. **Two plan notes were stale and are retired**: the observation-log item said
  `Action` refused `{"action":"adapter"}` on read-back (the variant reads and writes
  it — the cell proves it) and that the adapter half was unported. While narrowing
  the cell, the port's own spec wire turned out to state fewer facts than the OpenAI
  chat wire (no status, no projector), which is why the cells drive the chat wire
  over the HTTP client: a publication cell needs facts to publish. Coverage:
  `spec/crig/observe/adapter_publication_spec.cr` (4 cells), red first.

- Phase 12 — **liveness and the managed-tool contract** (6 ledger rows): a tool
  from a refreshable source can say whether its owner still serves it, and a sink
  installs such tools under generation tokens. `Tool::LivenessFn` is `Proc(Bool)`
  and `DynamicTool#is_live` asks it every time (true without a probe), so a tool
  can disappear between listings without a call failing — inline execution never
  consults it. `ManagedToolToken` is opaque identity equal only to itself, and
  copying it names the same generation (`#dup`/`#clone` return the token).
  **The plan's note that dropping a token retires the tool was wrong** and is
  retired: the token carries no drop rule, the *sink* compares generations, and
  `ManagedToolSink` states its three rules as the contract it is — atomic
  last-registration-wins installs, a dead tool skipped rather than installed, and a
  refresh that changes only the names whose expected generation is still current
  and removes names the source no longer offers. The spec implements one sink to
  pin all three. Two Crystal details are on record: an instance variable cannot
  name the alias (it is resolved before the alias' file loads, so the proc type is
  spelled out), and a spec helper taking a probe takes it as an argument, not a
  block. Coverage: `spec/crig/tool/liveness_and_managed_spec.cr` (7 cells), red
  first.

- Phase 12 — **the memory and retrieve adapters** (7 ledger rows): the last two
  backend families a bus wraps. `MemoryAdapter` serves `load`/`append`/`clear` as
  `MemoryOutcome` answers under the bare `memory` key or `memory:<label>`, generic
  over the backend because the bus only needs the three calls; `RetrieveAdapter`
  serves `top_n` as scored documents and `top_n_ids` as ids under `retrieve` or
  `retrieve:<label>`. **The id-only arm found a gap in a trait**: the port's
  `VectorStoreIndex` stated only the scored search, so `top_n_ids` is now part of
  it — upstream's trait has both, and the retrieval effect serves both. The cell
  also pins that a `clear` reaches the backend rather than only the answer. The
  spec's index is a scripted `VectorStoreIndex`, so both arms are read without an
  embedding model. Coverage:
  `spec/crig/serve/memory_and_retrieve_adapters_spec.cr` (7 cells), red first.

- Phase 12 — **the tool adapters** (8 ledger rows): a tool is a handler.
  `ToolAdapter` wraps the port's erasure (`ToolDyn`) under `tool:<name>`, serves a
  tool call with the context the dispatch lends — `Serve.dispatch_context` gives
  the caller's inbound values via `for_dispatch` and attaches every dispatch
  scope — and hands what the tool published back through
  `Serve.publish(dispatch, context)` into the dispatch's `PublishedContext`, so a
  result is data and never a runtime handle. A dispatch naming *another* tool is
  an `internal` report, because key routing must not run a tool the handler was
  not bound to, and a tool that raises answers as a *failed tool result* rather
  than a failed dispatch, which is what a consumer can read.
  `ToolAdapter.retrievable` carries the embedding description and states its
  constraint at compile time (upstream's `Result` over a serialization failure has
  no counterpart here — the context is already JSON). `ToolFn` is the
  runtime-defined handler: `ToolCallback` is its block, served with the same
  context and publishing the same way. Coverage:
  `spec/crig/serve/tool_adapter_spec.cr` (8 cells), red first — validated through
  the full suite, because a single-file run hits the codegen bug the porting notes
  already describe.

- Phase 12 — **the dispatch scopes** (10 ledger rows): the runtime handles a
  driver lends to one call. `Tool::Scopes` is the set, `Dispatch#with_scope`
  attaches one and `#for_inner` shares them, and a tool call is lent them through
  `ToolContext#with_scope(s)`/`#scope(T)`/`#clear_scope`; `Tool::PublishedContext`
  is the recorder a driver shares with its sink — `publish` drops the handles first
  so a record never holds a runtime handle, `take` consumes it, and a second
  publish replaces the first; `ToolContext#with_result_context` restores durable
  output while keeping the dispatch's inbound values. **The registered blocker was
  wrong, and the cells found the real shape**: Crystal forbids an *instance
  variable* typed `Object` or `Reference` (an `Array(Object)` local is fine), so
  each handle travels in an abstract `ScopeBox` whose `ScopeOf(V)` keeps the value
  at its own type and whose `value : Object` is only a *method* return. That
  expresses upstream's `Vec<Arc<dyn Any>>` + downcast faithfully: any host type
  attaches without a registry, the first handle of a type is the one read, and an
  unattached type is a miss. The stale "needs a typed slot like
  `ToolContext`'s map" note is retired from the plan, the chunk table and this
  block. Coverage: `spec/crig/serve/scopes_spec.cr` (8 cells), red first.

- Phase 12 — **the layer vocabulary** (7 ledger rows: `Decision`, `Verdict`,
  `Intercept`, `Layer`, `Decision.deny` twice, `decisions_and_verdicts_are_data`):
  host policy around a handler. A `Layer` is a `Serve` whose descriptor is the
  inner's with the layer's name **outermost first**, so `handler.layered(a).layered(b)`
  runs `b.before` first and `a.after` first. `before` returns `Decision` — serve,
  patch the effect, or deny — and a patch is validated *before* dispatch: a family
  change or a tool-target change is an `internal` report naming both sides and
  never reaches the handler (arguments may be patched). A denial discards the
  record and answers with its report; the cell pins that a `denied` and a
  `cancelled` denial each travel as given. `after` returns `Verdict` — keep, or
  replace — and a replacement leaves the handler's own answer in the record while
  `Dispatch#replaced_by` names the layer the consumer's answer came from. Over a
  streaming dispatch the layer decides through `LayerStream` when the fold
  arrives, so the events are already delivered: a kept answer changes nothing, a
  replaced *failure* raises after the events (the terminal item is what it
  replaces, as upstream replaces that item), and a replaced *answer* becomes the
  `internal` report saying it cannot follow events already delivered. Both value
  types carry upstream's tagged wire forms, with a payload's fields beside the
  tag. `a_dropped_layer_resolves_its_record_exactly_once` stays registered: it
  needs the deferred-answer machinery (`Resolver`), not the layer. Coverage:
  `spec/crig/serve/layer_spec.cr` (13 cells), red first.

- Phase 12 — **the registry's handler door** (7 ledger rows: `completion_handler`
  and the six `registry/tests.rs` cells, one of them a row that had claimed more
  than it covered): a stored configuration or reference now becomes a *handler* a
  host can register — `ProviderConfig#completion_handler(label, model, http)` is
  the model door wrapped in `CompletionModelAdapter`, erased, and it fails where
  the model door does. The five cells around it pinned the rest of what a stored
  document carries: both doors of a dual-format vendor resolve to their own
  endpoint and dialect, the Responses preamble lands in `instructions` or, when
  the document says `input_system_messages`, as a `system` item in `input`, and
  an Anthropic document's `version`/`betas` reach `anthropic-version` and the
  joined `anthropic-beta` beside the rehydrated `x-api-key`. **The Copilot cell
  found a real gap and closed it**: the port kept token-derived routing in the
  Copilot *client*, so a registry preset could never reach the account's host.
  `Dialect#default_endpoint` is now ported (upstream's hook), `OpenAIConfig.with_key`
  consults it, Copilot's dialect states the derivation, and
  `Copilot.base_url_from_token` moved to the module function upstream has.
  Coverage: `spec/crig/providers/registry/handler_door_spec.cr` (6 cells), red
  first.

- Phase 12 — **the model adapters** (2 ledger rows, plus the erased model's row
  rewritten): a model is a handler. Upstream has one generic
  `ModelAdapter<Op>` with an impl per operation; Crystal states the three as
  `CompletionModelAdapter`, `EmbeddingModelAdapter` and `RerankModelAdapter`,
  because a generic type resolves no `Op::Response` in a signature. Each wraps an
  erased `Driver::DynModel` under a label, advertises the family descriptor with
  the capability snapshot the model reports (`model:`/`embed:`/`rerank:<label>`),
  answers its own family, and refuses another with `Serve.wrong_family` (a
  `handler_unavailable` report naming both). The completion adapter hands the
  dispatch's provider context to `call_observed`/`stream_observed` — the cell
  drives a real attempt and reads the facts off the observation log, so a
  dispatch's context reaches the driver instead of being dropped — and answers a
  streaming dispatch with the model's relay; the embedding adapter refuses images
  (a wire embeds one modality); the rerank adapter maps the bus's request onto the
  operation's. **The slice turned up a compiler bug worth more than the feature**:
  Crystal 1.22.3's codegen aborts (`BUG: ... has no type`) on virtual dispatch
  over the erased boxes and on some generic-iterator and nilable-struct-condition
  shapes, so `ErasedModel` and `ErasedStream` became boxes of proc calls (no
  dispatch to get wrong), `RelayIterator` became the concrete `RelayedIterator`,
  and the porting notes now say to diagnose a red spec with the whole suite, never
  a single file. Coverage: `spec/crig/serve/completion_model_adapter_spec.cr` (6
  cells), `spec/crig/serve/embedding_model_adapter_spec.cr` (4),
  `spec/crig/serve/rerank_model_adapter_spec.cr` (3), red first.

- Phase 12 — **the handler runtime with the reply observer** (17 ledger rows: 16
  `ported`, and `HandlerFuture` now a documented `intentional_divergence`): a
  handler's interface and its erasure, plus the recording that runs between them.
  `Serve` is `descriptor` + `serve(kind, dispatch) -> Reply`, `Handler` is its
  erased half, `HandlerErased` is upstream's blanket impl (serve, then hand the
  reply to `Reply#observed`), and `ErasedHandler` is the box a dispatcher holds —
  itself a `Serve`, so it can be registered or re-erased. The observer is
  `Observe` + `Observed` (told once; `#abandon`/`finalize` is upstream's `Drop`
  cancellation) with `ObservedStream` recording each item and the answer the
  terminal carries, and `Dispatch` gained `#with_observer` (the observer's
  provider context, explicit-over-run), `#taken_observed`, `#discard`,
  `#patched` and the folded slot `#for_inner` forwards. `Reply#into_stream` and
  `Operation::Completion.events_of` landed so a handler's stream can be observed
  at all, with `RefusedStream` standing for upstream's one-`Err` stream (the port
  raises). **Two divergences on record**: `serve` answers a `Reply` directly
  (Crystal has no futures, so `HandlerFuture` has no counterpart) and the family
  is the descriptor's rather than an associated type. **The re-emission cell
  caught a real gap**: `Turn#write_call` dropped a dual call id, so
  `CallDraft#call_id` now keeps it. Coverage:
  `spec/crig/serve/erased_handler_spec.cr` (8 cells, including the 6-shape
  observer-invisibility matrix), `spec/crig/serve/observe_spec.cr` (10 cells,
  including the two upstream dispatch-context cells),
  `spec/crig/serve/reply_spec.cr` (5 more cells) and
  `spec/crig/operation/completion_events_spec.cr` (2 cells), red first.
