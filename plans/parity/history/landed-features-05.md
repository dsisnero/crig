# Landed feature history — part 5

**Status: archived snapshot (2026-11-28).** Historical figures and next steps
are preserved as recorded; resume only from [the live roadmap](../../parity.md).

- Phase 12 — **`Reply`**, the serve layer's second value (7 ledger rows: six
  `ported`, `Reply` itself `partial`): a handler's answer is either a unary
  outcome — an `Outcome` or the `ErrorReport` of a setup failure, the union
  `EffectRecord` already uses — or an owned stream of the reply's relays, which a
  relay-shaped handle is handed on as unchanged and a typed driver stream reaches
  through the existing `Streamed#into_relay`, so nothing is re-wrapped.
  `into_outcome` folds a stream to its first outcome and reports a stream that
  ended without one as **truncated** (`Serve.stream_truncated`, kind `response`,
  retryable), never as an empty answer; `StreamTap` yields that outcome once and
  nothing after it. **The failure decision is named in the cell**: a stream's
  in-band failure is *not* stored, because the port's relays raise it when the
  item is pulled, so the stream arm holds only items and the fold turns the raise
  into the report a caller reads — upstream's tap yields the first error item,
  which is the same answer through the port's vocabulary. Upstream's crate-private
  `folded_outcome` is `into_outcome(folded = nil)` here (Crystal has no crate
  visibility a spec or another file could call), reading the `Folded` slot a
  layer's tap writes; a stream whose tap wrote nothing is truncated even when its
  terminal arrived, which is what makes the slot load-bearing. A failure that
  carries no report at all crosses the fold as an `internal` one instead of
  escaping it. Coverage: `spec/crig/serve/reply_spec.cr` (10 cells), red first.

- Phase 12 — **`Dispatch`**, the serve layer's first value (6 ledger rows, one
  `partial`): the context for one effect — the id, whether the consumer asked for
  a stream, the provider observation context with its **explicit-over-run**
  precedence, and the shared slot a layer's replacement verdict is named in, so a
  verdict taken inside the layers is visible to the driver that built the
  dispatch. `#for_inner` forwards all of it. **Scopes are not here and the reason
  is on record**: upstream holds `Arc<dyn Any>` and downcasts; Crystal can type
  neither an ivar nor an array with `Object`, so a runtime scope needs a typed
  slot like the port's own `ToolContext` map — a decision, registered in
  `plans/v43.md`, not a transcription. The reply observer and the folded tap wait
  for `Reply`. Coverage: `spec/crig/serve/dispatch_spec.cr` (3 cells), red first.

- Phase 12 — **the row algebra's rows re-pointed** (16 ledger rows), and one new
  cell. The row algebra landed early in this phase, but its per-`func` rows and
  four of its cells still said `missing` — the ledger's `missing` bucket at 198
  was hiding finished work, which is exactly what the plan warns a fresh session
  not to trust. Each row was checked against the port's code and specs rather
  than assumed: the ten table questions (`insert` reporting what it displaced,
  `insert_if_absent` keeping a present key, `remove`, `get`, `contains_key?`,
  `keys`/`iter` in key order, `len`, `empty?`, `new`) now have one cell that
  drives them all — added this commit, since the existing cells only reached them
  through `subset_of?`/`diff`/serialization — and `is_subset_of`/`diff` name the
  cells that already covered them. Four upstream tests move to `ported` with the
  port's cell that mirrors each. Coverage: `spec/crig/effect/row_spec.cr`
  (5 cells now), the new one green on first run because it characterizes behavior
  that had already landed.

- Phase 12 — **the provider registry's model door** (4 ledger rows): a stored
  configuration or reference becomes a running model —
  `ProviderConfig#completion_model(model, http)` builds each format's own wire
  over `Driver::HttpTransport` and erases it, `ProviderRef#completion_model`
  reads the reference's credential from the environment, and
  `#completion_model_with` takes the caller's. Two Crystal-specific shapes: one
  erased-model overload **per wire**, because a union of wires resolves no `Op`
  (`completion(model)` returns `ChatWire | Responses`), and `ProviderConfig` had
  to gain `api_key_env` so a configuration outside the catalog can name the
  variable its credential comes from. **Gemini's branch states the gap** rather
  than returning a model that cannot send: its generate-content wire is Phase 9's
  deferred work. Coverage:
  `spec/crig/providers/registry/live_half_spec.cr` (5 cells, driven end to end
  through a recording client — the endpoint and the credential come off the
  request), red first. The **handler door** (`completion_handler`) is next: it
  needs `serve`'s `ErasedHandler`/`ModelAdapter`, and the five
  `registry/tests.rs` cells ride that.

- Phase 12 — **closing a streamed attempt** (2 ledger rows), which finishes the
  observation seam: the driver hands the reply its `AdapterContext`, and
  `Streaming::Streamed` closes the attempt with how the reply actually ended —
  `terminal` when the provider's terminal record arrived, `eof { after }` when the
  transport ran out first, and the failure's own ending for an in-band error. Two
  details are load-bearing: **a truncated reply is an EOF, not a failure** (the
  send completed; the provider just never ended its reply), and the EOF's count is
  the frames the reply really read, never a guess. `AdapterContext#finish` is
  idempotent, so the first path to the end closes the attempt and a second
  `finish` is the same closed reply. `AdapterEnding.for(error)` states the
  failure mapping once, for a provider error and for anything else. Coverage:
  `spec/crig/driver/observed_stream_spec.cr` (4 cells), red first; both
  `stream_observed` rows are `ported` now.

- Phase 12 — **the driver's observation seam** (5 ledger rows): an observed call
  now names an `AdapterContext` **per call** instead of per transport. The context
  rides `Wire::Exchange` — upstream's second exchange field, which the port had
  documented as "not ported yet" — so an `Observe::ObservingTransport` opens the
  attempt from it, mirrors the reply's status and the projector's facts through
  its sink (the value record and the observation log both, one sink), and the
  **driver closes** the attempt: `decoded` on success, an `error` ending carrying
  the failure's boundary, kind, status and retry verdict otherwise, encode
  failures included. `AdapterContext#finish` stays silent when its transport
  never observed the send, which is what upstream's uninstalled slot does. Both
  `DynModel#call_observed` and `Driver::Model#call_observed` record the same
  facts (the spec drives both). The **streamed** observed call opens and records
  its attempt but does not close it — a streamed reply ends after the driver has
  returned it — so `stream_observed` stays `partial` with that reason and the
  next slice is named. Coverage: `spec/crig/driver/observed_call_spec.cr` (4
  cells), red first.

- Phase 12 — **`DynModel`, the erased model** (13 ledger rows): a handle over one
  operation whose wire and transport are gone, so a consumer can hold models of
  different providers in one collection and drive them through one type —
  `name`, `id`, `capabilities`, `call`, `stream`, built by `Model#erase`. The
  design was smaller than the plan's earlier note implied, and worth writing
  down because the next erasure copies it: an **`ErasedModel(Request, Response,
  Stream)`** abstract class holds the two calls, a **`ModelErased(W, T, …)`**
  adapter forwards to `Driver::Model` so erasure changes nothing the caller
  reads, and a second box — **`ErasedStream(E, Response)`** with `next_item` and
  `finish` — erases the reply's `Op`/`Event`/`End`/`Fold` parts, which upstream
  gets for free from `Streamed<Op>`. Two port-specific notes: the driver's
  **synchronous fold** means the erased interface states `call` and `stream`
  separately rather than one `open(mode)` (upstream returns a `Streamed` it
  finishes immediately for the unary case), and `erase` must be written in a
  method body because `W::Op::Request` resolves nowhere else — binding a type to
  a local and using it as a generic argument does not parse. Its three callable
  cells are ported; the fourth (a call outliving a borrowed prompt) is a
  borrow-checker fact Crystal states as value semantics, and the cell says so.
  Coverage: `spec/crig/driver/dyn_model_spec.cr` (4 cells), red first.
  **Still missing from the item**: `call_observed`/`stream_observed`, which wait
  on a driver observation seam that does not exist yet (registered above).

- Phase 12 — **`AdapterContext`** (10 ledger rows), the live half of the
  provider-boundary story and the last piece of the observation vocabulary: the
  witness-bound context whose `begin` allocates the next send ordinal and records
  `started` under a credential-free route, whose `for_host_attempt` shares the
  witness, the operation and the **send counter** while keeping its own subject
  and host ordinal (so a concurrent retry cannot relabel an in-flight fact —
  the spec pins the six `(send, host)` pairs), and whose allocation **stops
  rather than wrapping**: the last ordinal is usable, says
  `identity_exhausted`, and the next `begin` returns nothing instead of reusing
  an id. An attempt closes once, records a `dropped` ending when the caller
  never closed it, and suppresses a repeated identical response. Two details are
  named rather than hidden: `#abandon` is the explicit close (Crystal's GC
  finalizer is only the best-effort equivalent of upstream's `Drop`), and
  `#with_last_ordinal` states the counter position upstream's spec reaches into.
  All five `observe/adapter/tests.rs` cells are ported, including the
  `context_is_not_part_of_serialized_completion_requests` rule and the
  diagnostic-scrub comparison. Coverage:
  `spec/crig/observe/adapter_context_spec.cr` (6 cells), red first. Next: the
  erased model and the local wire.

- Phase 12 — **the provider-boundary fact** (7 ledger rows), which closes
  `Action`'s last variant and the promise the observation log left open:
  `AdapterObservation` (the event-carrying fact with its `operation`, one-based
  `attempt`, independent `host_attempt` and `analysis`), `AdapterAnalysis` (the
  volatile diagnostics a comparison **strips**, while the correlation it keeps is
  what makes two traces differ), `AdapterEnding` (the `ending`-tagged closing
  vocabulary — decoded, terminal, dropped, eof, partial_frame, and a failure that
  states its boundary, kind, status and retry verdict, with `status` written even
  when the failure reported none). `AdapterEvent` was only half-ported: it carried
  the three projector kinds the wires emit and nothing else, so it gained
  upstream's other six (`started`, `response`, `transport_eof`, `finished`,
  `corrupt`, `identity_exhausted`) and a wire form, and `AdapterVerdict`/
  `AdapterUsage` gained theirs so the event can carry them. Two ameba complexity
  ceilings were met by splitting the writers per kind rather than disabling the
  rule. Coverage: `spec/crig/observe/adapter_observation_spec.cr` (10 cells), red
  first. Next: `AdapterContext` and the five `observe/adapter/tests.rs` cells.

- Phase 12 — **the observation log** (43 ledger rows, the largest single slice of
  the phase): `Observation` (sequence, subject, stage, emitter, action, and a
  host-clock measurement), `Subject` (six optional fields, because a fact exists
  before an effect has an id and a run-level fact has no effect at all),
  `Action` (eleven of upstream's twelve variants), `OutcomeSummary`,
  `ObservationTrace`, `ObservationLog` and the `Clock`/`Witness`/`HostAction`
  traits, plus the trace comparison upstream keeps in `test_utils`
  (`Comparison`/`Divergence`/`compare`, placed in `spec/support/` as the cassette
  replay half is). The three properties worth naming: a **capture** keeps the
  first facts and counts the rest dropped while a **ring** keeps the last and
  counts evictions — the spec's six-row table drives both across the capacity
  boundary — `#drain` takes what is kept while the session and the sequence
  continue, and a later fact **reopens a finalized capture even when the fact
  itself is dropped**. All eight upstream `observe/tests.rs` cells are ported.
  Two things were resolved rather than transcribed: `Action`'s **`Adapter`
  variant is deferred** (the port reads a provider-boundary attempt as a value,
  not a bus event, so `{"action":"adapter"}` is refused on read-back rather than
  read as something it is not), and instantiating `Observation.from_json`
  exposed a **latent `raise` parse bug** in `Emitter.new(pull)`/`Reason.new(pull)`
  (`x || raise E.new(a, b)` parses as `raise(E.new(a), b)`) that had never been
  compiled because nothing called them. Coverage:
  `spec/crig/observe/observation_log_spec.cr` (9 cells), red first. Next: the
  adapter half, which unblocks `Action`'s last variant.
