# Phase 14 — observe, telemetry, serve and effect

Status: **complete** (2026-12-09). Last feature: **14F, the observation trace's
full-width usage read-back**, which closes the phase. Next phase: **Phase 15 —
non-core companion crates: scope decisions**. Entry point:
[parity.md](../../parity.md) → **Pick up here**.

Upstream: rig-core v0.44.0 at `2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`,
`vendor/rig/crates/rig-core/src/{observe,telemetry,serve,effect}`. The phase's
path delta is `plans/inventory/v44_delta_triage.tsv` (`phase_14`, 16 paths, one
added: `src/test_utils/trace_capture.rs`).

## What the phase owes

1. **Telemetry records streaming as `gen_ai.request.stream`, not as an
   operation** (#2724) — **landed 14A**:
   - `telemetry/gen_ai_operation.cr`: `ChatStreaming`, `Interactions` and
     `InteractionsStreaming` collapse into `Chat` — `as_str` answers `"chat"`
     for all four, and `implied_streaming` is what tells the builder which
     delivery mode the caller meant. The pin keeps the variants `deprecated`;
     the port states the same behaviour (each variant's doc comment names the
     operation it maps to).
   - `telemetry/span_builder.cr` (and `telemetry.cr`'s field constants): a
     `gen_ai.request.stream` field declared on every canonical completion span
     (empty until the builder states it) and a `streaming` verb that sets it.
     The verb is seeded from `implied_streaming`, so a deprecated variant
     carries the flag; a stated mode overrides it; a completion that states none
     records nothing; a modality span neither declares nor records it. A
     conforming parent that never declared the field is still adopted and cannot
     carry it — upstream's `Span::record` ignores an undeclared field, and the
     delivery mode is deliberately not one of `COMPLETION_PARENT_REQUIRED_FIELDS`.
   - `Operation::Completion` is the one caller: it states
     `.streaming(call.mode.streaming?)` and falls back to `Chat` (upstream
     `Descriptor::telemetry`'s `map_or`), so the `chat_streaming` default
     operation and its `default_telemetry` helper are gone.
   - Cells: `spec/crig/telemetry/gen_ai_operation_spec.cr` (the operation /
     canonical-name matrix and the implied-mode matrix),
     `spec/crig/telemetry/streaming_flag_spec.cr` (the pinned completion field
     list, the flag on a streamed and a unary completion and on a completion
     that states none, a modality span ignoring it, and an adopted parent
     reporting the standard operation plus the flag), and the re-pointed
     `spec/crig/operation/traced_spec.cr`, `spec/crig/telemetry/span_builder_spec.cr`
     and `spec/crig/wire/wire_model_spec.cr`.
   - Ledger: `src/telemetry/mod.rs::func::streaming` and
     `src/telemetry/tests.rs::test::adopted_completion_parents_report_the_standard_operation_and_stream_flag`
     are ported (missing 118 → 116; the untriaged-marker ratchet in
     `spec/crig/ledger_triage_spec.cr` moved 117 → 115); the `GenAiOperation`
     and `SpanBuilder.new` rows are re-pointed.
2. **`observe/adapter` adoption and near-miss cells** — **landed 14B**. The
   eight projections (`adapter_event`, `adapter_attempt`, `adapter_verdict`,
   `adapter_usage`, `adapter_analysis`, `adapter_context`, `adapter_ending`,
   `adapter_error_boundary`) were read against the pinned `observe/adapter.rs`:
   the release's only structural change is that `lenient_count` left the module
   (the projectors state the rule inline), which the port's
   `Crig::Observe.lenient_count` already mirrors. Two behaviours the corpus
   named were genuinely missing and are now ported:
   - `Crig::Observe.request_secrets(request)` (upstream `scrub::request_secrets`):
     each credential header's value and its token after the scheme
     (`authorization`, `x-api-key`, `api-key`, `x-goog-api-key`) plus the URI's
     credentials, origin-form targets included. `ObservingTransport` derives every
     attempt's secrets from the request it sends, so a projector that forwards a
     credential is scrubbed without the caller passing it.
   - `Crig::Observe.scrubbed_headers(headers, secrets)` (upstream `scrub::headers`):
     the fixed ten-name allowlist, each value scrubbed — `retry-after` kept,
     a credential echo `[redacted]`, an oversized value `[truncated]`, and a
     cookie/authorization/arbitrary `x-*` never persisted. The reply's headers
     now ride as the response fact's analysis on success **and** on failure
     (upstream `AdapterSlot#response_with_headers` / `fail`), and the value
     record keeps them.
   - Files: `src/crig/observe/{request_secrets,scrubbed_headers}.cr`, the
     `ObservingTransport`/`AttemptObservation` seam, and cells
     `spec/crig/observe/adapter_diagnostics_spec.cr` plus the new
     `spec/crig/observe/observing_transport_spec.cr` blocks.
   - `AdapterAnalysis` now writes both fields as the pin's derived serde does —
     `response_id` and `headers`, null when the transport stated nothing — so an
     empty allowlist (`{}`) stays distinguishable from no header map (null).
   - Corpus state: the pin's 17 `observe/adapter/tests.rs` cells all name a port
     cell. The closure cells (`stream_terminal_eof_error_and_drop...`,
     `corrupt_frame_is_evidence...`) are carried by
     `spec/crig/driver/observed_stream_spec.cr` over the port's own wire; the
     pin's Gemini-specific event lists and header tables are covered by the
     projection and diagnostics cells rather than by a Gemini-provider replay.
     `AdapterUsage`'s own reader is the pin's strict integer-or-null rule; a
     count past `Int64::MAX` still cannot round-trip a stored trace because the
     layers above it read through `JSON::Any` — registered below as a work item,
     not claimed as a divergence.
3. **`serve/{handler, writer, adapters, layer, recorder}` follow Phase 5's
   one-step fold; `effect/mod.rs`** — **landed 14C**. v0.44 made a streamed
   reply's origin a first-class fact:
   - `Reply#into_stream` re-emits a completion answer as its origin, its events,
     then the response (`src/crig/serve/reply.cr`); a written reply already sent
     its origin first.
   - `Serve::Observe#origin(origin)` is required and the default `stream_item`
     routes a kept `Relayed::Origin` to it, so a recording observer cannot drop
     where a reply came from (`src/crig/serve/observe.cr`).
   - `Serve::Recorder#origin(id, origin)` is required for the same reason
     (`src/crig/serve/recorder.cr`).
   - Cells: the pin's `a_written_reply_names_its_origin_before_its_first_item`
     in `spec/crig/serve/writer_spec.cr`, the re-emission's origin in
     `reply_spec.cr`, the observer's `origin` in `observe_spec.cr`, and the
     re-pointed erased-handler count. The ledger's last missing `serve/` row is
     closed (missing 116 → 115; the untriaged-marker ratchet 115 → 114).
4. **`telemetry/equivalence_tests.rs` as the equivalence matrix** — **landed
   14D**:
   - `spec/crig/telemetry/equivalence_matrix_spec.cr` carries the pin's 35 cases,
     one JSON line each: every completion operation (including the three
     deprecated variants) × plain/streamed × fresh/adopted-with-system, the
     ambient child, the five modality spans, a modality span under a parent, the
     three operation folds plus transcription, and the span combinator on a
     native response. Each line pins the span's name, target, parent, declared
     fields and every recorded value; the pin's table and the port's differ only
     in the target names (`crig::…`).
   - `spec/support/trace_capture.cr` is the capture the table reads through: the
     pin's `test_utils::TraceCapture` (spans with their initial values, later
     records, parent names, typed JSON values, summary, warnings, `values_of`,
     `clear`), as a `MockSubscriber` subclass with a current-span stack rather
     than a `tracing-subscriber` layer over a registry.
   - The release's content half, both ported in 14D:
     `TelemetryPart::Opaque` (an opaque output part is `{"type":"opaque","kind":
     <its type>}`, `unknown` when it names none) and the reasoning part's single
     `text` (already the port's shape; the cell now says why).
   - The matrix found and closed a real gap: an **adopted completion parent did
     not record the request's opted-in system instructions**. It is recorded now,
     with its own cell in `spec/crig/telemetry/span_builder_spec.cr`.

## Deferred into this phase (from 14B): a full-width usage count in a stored trace

Work item **14F**. Pinned `AdapterUsage` derives serde over `Option<u64>`
counters, so a stored observation trace holds a count up to `u64::MAX` exactly.
The port reads that
trace through `JSON::Any` at every layer — `ObservationTrace#from_json` →
`Observation` → `Action` → `AdapterObservation` → `AdapterEvent` →
`AdapterUsage` — and `JSON::Any` holds `Int64`, so a count past the signed range
cannot round-trip today (it fails while the enclosing event is materialized,
before `AdapterUsage`'s own reader runs). This is not a divergence and not a
regression: 14B made `AdapterUsage`'s own reader the pin's strict integer-or-null
rule (a `JSON::Serializable` derive over `UInt64?`, so it already reads the
token exactly; `spec/crig/observe/adapter_usage_spec.cr` pins the full-width and
refusal cells), and the remaining gap is the JSON::Any seam above it. Port that
seam to the pull parser and add a trace round-trip cell with a count of
`UInt64::MAX`. Keep
`spec/crig/observe/adapter_usage_spec.cr`, the "reads every event back" and
"writes the correlation beside the event" cells in
`spec/crig/observe/adapter_observation_spec.cr`, and
`spec/crig/observe/{observation_log,adapter_publication}_spec.cr` green.

## Full-width stored effect history (Phase 6 slice 32) — **landed 14E**

Pinned `effect/mod.rs::{MemoryOp, MemoryOutcome, Outcome, EffectRecord}` derives
serde over nested `Message` histories. The core Message/request readers already
retained UInt64 source offsets, but the enclosing effect readers first
materialized `JSON::Any`, which narrows a value past the signed range (and
rejected the token outright once it exceeded `Int64`). All four now read each
field as its own token through `Crig::Completion::StoredObject`:

- `MemoryOp` and `MemoryOutcome` decode their `messages` from the raw array
  token; `Outcome` hands each variant its payload document built from the raw
  tokens (`StoredObject#without`), and `EffectRecord` reads `id`/`parent` with
  `to_u64` (full width), its `key` as a string, and its `Outcome`/`ErrorReport`
  arm from the raw `{"Ok"…}`/`{"Err"…}` payload.
- `CompletionResponse.erased_response` gained a document-string door (the
  `JSON::Any` form delegates to it), so a completion inside an outcome no longer
  narrows its typed fields before `StoredObject` sees them.
- Cells: `spec/crig/effect/full_width_history_spec.cr` — a memory append
  (request door), a memory load (answer door), a completion outcome, and a whole
  record (id, parent, nested history) — each asserting the adjacent
  `UInt64::MAX - 1`/`UInt64::MAX` endpoints survive; red on the old readers
  (`Invalid Int64: 18446744073709551614`), green now. The named specs stay green:
  `spec/crig/effect/{request_payloads,outcome_payloads,outcome,effect_record}_spec.cr`
  and `spec/crig/completion/stored_history_offsets_spec.cr`.
- Not claimed: the providers' own raw JSON (`Outcome#custom`'s payload,
  `CompletionResponse#raw`) stays `JSON::Any` — that is the distinct
  provider-integer boundary Phase 9 owns.

## Exit conditions

- Every `plans/v44.md` Phase 14 item is checked, or its behaviour is registered
  in the phase that owes it.
- The ledger's three missing rows under `observe/`/`telemetry/`/`serve/` are
  ported or re-pointed (both telemetry rows closed in 14A; the
  `serve/handler` origin cell remains); `make inventory` passes.
- `spec/crig/telemetry/**`, `spec/crig/observe/**`, `spec/crig/serve/**` and
  `spec/crig/effect/**` are green, including the equivalence matrix.
- `make format`, `make lint`, `make test`, `make inventory` and the no-codegen
  build pass.
