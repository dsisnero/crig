# Landed feature history — part 16

**Status: archived snapshot (2026-11-28).** Historical figures and next steps
are preserved as recorded; resume only from [the live roadmap](../../parity.md).

- `fc0674c` Phase 4 — the `error/tests.rs` taxonomy ledger is closed. Every cell of that
  file now has a ported counterpart or is registered at the phase that owns its
  column, and the ledger is written out in the plan. Two cells were the gaps:
  `wrapped_memory_error_retains_nested_sources` needed what upstream's
  `Backend(Box<dyn Error>)` carries, so `MemoryError.backend(error)` now wraps
  its cause (upstream's `"Memory backend error: <display>"`) and the report's source chain
  reaches the nested error; and the
  `reports_match_the_replaced_error_enums` goldens were missing their
  `HttpError(Instance)` row (message, retry verdict). Registered elsewhere:
  the goldens' `boundary` column and
  `response_shaped_faults_report_the_decode_boundary` are Phase 6's
  `ProviderError#boundary`, and the four `vector_*`/`retrieval_wrapping_*`
  cells are Phase 10's `ErrorReport.from(VectorStoreError)` — both lists name
  them. Coverage: `spec/crig/memory_spec.cr` and
  `spec/crig/provider_error_spec.cr`. `make format`, `make lint`, `make test`
  (3009 examples) green.

- `12aa329` Phase 4 — the tool and memory reports: a tool failure is now an
  `ErrorReport`. `ToolExecutionError#report` builds `ErrorKind::Tool` carrying
  the tool's own classification, its retry verdict, the message and the tool's
  code/http status/refusal; `#is_retryable?` answers the explicit override first
  and the kind's default second, so `retryable`, `is_retryable?` and the report
  agree for all nine kinds. Because a Crystal enum holds no data, the payload
  travels beside the kind on `ErrorReport#tool_kind` and the report's JSON —
  now hand-written so the field can take two shapes — states it as upstream's
  externally tagged enum does (`{"kind":{"tool":"timeout"}}`), refusing a pair
  that disagrees in either direction. `ErrorKind` gained `Tool`,
  `MemoryBackend` and `MemoryPolicy`; `MemoryError#report` maps its three kinds
  and is never retryable; `ErrorReport.source_chain` is the one chain helper the
  provider, tool and memory reports share. `ToolErrorKind` moved to
  `src/crig/tool/error_kind.cr` — one table for name, default retryability and
  default feedback — and `ToolExecutionError.new` now starts its verdict at the
  kind's default, as upstream's constructor does. Coverage: new
  `spec/crig/tool/error_report_spec.cr` (the three ported cells, the wire form
  and its round-trip, and the invariant), the `memory_error_kinds` cell in
  `spec/crig/memory_spec.cr`, and the kind-code cell in
  `spec/crig/provider_error_spec.cr`. `make format`, `make lint`, `make test`
  (3008 examples) green.

- `8295e5b` Phase 4 — the credential check reaches the client surface: `OpenAI::Client`
  gains `#config` (the OPENAI dialect, its credential, base URL and
  instruction placement) and `#verify`, which builds the dialect's verify wire
  and drives it through `Driver::Model` + `HttpTransport`, so the check is the
  dialect's `GET` with the bearer credential, a 401 or 403 is
  `ProviderError`'s `InvalidAuthentication` verdict (reply kept, never
  retried), and every other failure keeps its reply and retry verdict. The
  client includes `Crig::Client::VerifyClient`, giving that contract its first
  production implementor. The `Client::VerifyError` stand-in is **deleted**
  (upstream replaced the enum with `ProviderError`; `error/tests.rs` names the
  replacement), and the four cells that exercised it moved onto `ProviderError`.
  Coverage: new `spec/crig/providers/openai/client_verify_spec.cr` (5 cells: the
  check path and credential, the 401/403 verdict over a real reply, a 503
  keeping its reply and `Retry-After` verdict, the configuration the wire is
  built from, and the interface), the client-interface double, and the
  funnel/helper specs. Inventory: the v0.42 `VerifyError` rows are dropped and
  the three client `verify` methods are listed (OpenAI ported; Anthropic and
  Gemini `not started`, Phase 9). `make format`, `make lint`, `make test`
  (3002 examples) green.

Earlier work (and the per-item detail behind it) is in `git log --oneline`
and the checkbox list in [`plans/v43.md`](../../v43.md); each commit message names
the upstream revision and the gate result.
