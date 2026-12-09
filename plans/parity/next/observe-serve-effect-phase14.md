# Phase 14 — observe, telemetry, serve and effect

Status: **in progress**. Next feature: **14A, the telemetry streaming rule
(#2724)**. Entry point: [parity.md](../../parity.md) → **Pick up here**.

Upstream: rig-core v0.44.0 at `2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`,
`vendor/rig/crates/rig-core/src/{observe,telemetry,serve,effect}`. The phase's
path delta is `plans/inventory/v44_delta_triage.tsv` (`phase_14`, 16 paths, one
added: `src/test_utils/trace_capture.rs`).

## What the phase owes

1. **Telemetry records streaming as `gen_ai.request.stream`, not as an
   operation** (#2724):
   - `telemetry/gen_ai_operation.cr`: `ChatStreaming`, `Interactions` and
     `InteractionsStreaming` collapse into `Chat` — `as_str` answers `"chat"`
     for all four, and `implied_streaming` is what tells the builder which
     delivery mode the caller meant. The pin keeps the variants `deprecated`;
     the port states the same behaviour.
   - `telemetry/span_builder.cr` (and `telemetry.cr`'s field constants): a
     `gen_ai.request.stream` field declared on every canonical completion span
     (empty until the builder states it) and a `streaming` verb that sets it.
   - Ledger rows: `src/telemetry/mod.rs::func::streaming` (missing) and
     `src/telemetry/tests.rs::test::adopted_completion_parents_report_the_standard_operation_and_stream_flag`
     (missing). Cells: the operation/canonical-name matrix, the stream flag on a
     streamed and a unary completion, and an adopted completion parent
     reporting the standard operation plus the flag.
2. **`observe/adapter` adoption and near-miss cells.** The adapter projections
   (`adapter_event`, `adapter_attempt`, `adapter_verdict`, `adapter_usage`,
   `adapter_analysis`, `adapter_context`, `adapter_ending`,
   `adapter_error_boundary`) follow the pinned `observe/adapter.rs`; the
   recorded corpus is the near-miss set the pin's `observe/adapter/tests.rs`
   names. Files: `src/crig/observe/adapter*.cr`, `src/crig/observe.cr`.
3. **`serve/{handler, writer, adapters, layer, recorder}` follow Phase 5's
   one-step fold; `effect/mod.rs`.** The one remaining cell is
   `src/serve/handler/tests.rs::test::a_written_reply_names_its_origin_before_its_first_item`
   (missing): a written reply's stream carries `Origin` before its first item.
   Files: `src/crig/serve/{handler,writer,adapters,layer,recorder}.cr`,
   `src/crig/effect.cr`.
4. **`telemetry/equivalence_tests.rs` as the equivalence matrix** between the
   port's spans and the pin's: one cell per operation × delivery mode × adopted
   or fresh span, asserting the span name, the standard operation, the stream
   flag and the usage/content fields the pin records.

## Deferred into this phase (Phase 6 slice 32): full-width stored effect history

Pinned `effect/mod.rs::{MemoryOp, MemoryOutcome, Outcome, EffectRecord}` derives
serde over nested `Message` histories. The core Message/request readers now
retain UInt64 source offsets, but the enclosing effect readers still first
materialize `JSON::Any`: stand-ins `src/crig/effect/{memory_op,memory_outcome,
outcome,effect_record}.cr`. Replace their known typed-message dispatch when this
phase adopts the effect surface; do not narrow offsets or convert them to
`Float64`. Keep `spec/crig/effect/{request_payloads,outcome_payloads,outcome,
effect_record}_spec.cr` and `spec/crig/completion/stored_history_offsets_spec.cr`
green, and add full-width nested memory append/load/record tests before
signoff. Provider raw JSON integer limits remain a distinct boundary; this core
storage slice claims neither.

## Exit conditions

- Every `plans/v44.md` Phase 14 item is checked, or its behaviour is registered
  in the phase that owes it.
- The ledger's three missing rows under `observe/`/`telemetry/`/`serve/` are
  ported or re-pointed; `make inventory` passes.
- `spec/crig/telemetry/**`, `spec/crig/observe/**`, `spec/crig/serve/**` and
  `spec/crig/effect/**` are green, including the equivalence matrix.
- `make format`, `make lint`, `make test`, `make inventory` and the no-codegen
  build pass.
