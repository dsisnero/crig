# v0.43.0 Phase 0 — Delta triage and regression corpus

**Upstream baseline:** `d5a34986a1ad57f1e9c5984b82f8d7438ffc717e` (v0.42.0)
→ `654567eb64274fca00cab86cdd32c86b9913769e` (v0.43.0).

## Method and disposition

The exact `rig-core` file delta has 385 paths (191 added, 128 modified, 66
deleted) across 123 commits. It was obtained with
`git diff --name-status v0.42.0..v0.43.0 -- crates/rig-core` from the vendor
checkout. The checked-in, exhaustive result is
[`plans/inventory/v43_delta_triage.tsv`](./inventory/v43_delta_triage.tsv).

The v0.43.0 delta is roughly twice the size of v0.42.0 and is dominated by the
`archimpro`/driver/wire rewrite, so Phase 0 assigns every changed path to
exactly one later phase **by path heuristic** rather than by hand. The
`assigned_phase` column is therefore a planning starting point that Phase 1
onward must confirm against the actual upstream source and tests before
implementing. This triage never marks an unported behavior as ported.

| Assigned phase | Changed paths | Source-file-sized queue |
| --- | ---: | --- |
| 1 — collections/usage | 27 | `completion/`, `streaming/`, `provider_response`, `json_utils`, `effect/`, `memory` |
| 2 — wire/transport | 12 | `wire.rs`, `wire/`, `driver.rs`, `driver/`, `model/` |
| 3 — client collapse | 22 | `client/` capability and construction surface |
| 4 — operations/errors | 33 | `operation.rs`, `operation/`, `error.rs`, `error/`, removed `http_client/`, `tool/`, `markers.rs` |
| 5 — transcripts/ids | 4 | `transcript.rs`, `transcript/`, `id.rs`, `id/` |
| 6 — observe/telemetry | 20 | `observe/`, `telemetry/` |
| 7 — OpenAI family | 96 | `providers/{openai,openrouter,chatgpt,copilot,ollama,llamacpp,internal}` and OpenAI-family tests |
| 8 — Gemini | 27 | `providers/gemini` |
| 9 — other providers | 75 | `providers/{anthropic,cohere,voyageai,doubleword,huggingface,mistral,venice,registry,...}` |
| 10 — vector/embeddings/loaders | 28 | `vector_store/`, `embeddings/`, `loaders/`, `rerank` |
| 11 — media modalities | 9 | `audio_generation*`, `image_generation*`, `transcription*` |
| 12 — non-core crate splits | 0 | no `rig-core` source paths; scope/divergence decisions only (see `v43.md`) |
| 13 — corpus/reconciliation/release | 32 | `tests/` residual, release docs/metadata, `serve/`, `lib.rs`, `prelude.rs`, `test_utils/`, examples |

The table is derived directly from the 385 rows, not estimated from directory
size. Phase 12 intentionally owns no `rig-core` source path: it exists to make
the seven newly split workspace crates an explicit decision rather than an
omission. Phase 12's decision rule is **not** to mirror the upstream crate
boundaries as shards; a unit becomes a Crystal shard only when it carries an
optional/heavy dependency or an independent release cadence. See the mapping
table in [`v43.md`](./v43.md#phase-12--non-core-crate-splits-and-ecs-scope-decisions).
The phase count is a planning measure; current Crystal parity status
remains in `rust_port_inventory.tsv`, and a `missing` row is an explicit future
implementation obligation, not a Phase 0 failure.

## New workspace crates introduced at v0.43.0

These crates did not exist at v0.42.0. None add `rig-core` source paths, so they
are tracked in Phase 12. Under the Phase 12 decision rule they map to internal
`crig` modules rather than new shards, except where noted:

- `rig-cassette` (record/replay, made publishable) — test-only `spec/support/`
  tooling; extract a dev shard only if reused by `crig-sqlite`/`crig-postgres`.
- `rig-ecs` (Bevy-based runtime) — not portable; document as divergence.
- `rig-http` — internal `Crig::HttpClient` (already present in `crig`).
- `rig-reqwest` (bundled transport, split out of `rig-core`) — internal transport
  over stdlib `HTTP::Client`.
- `rig-rmcp` (MCP tool support, split out of `rig-agent`) — existing
  `dsisnero/mcp.cr` dependency.
- `rig-tungstenite` (WebSocket transport) — internal over stdlib
  `HTTP::WebSocket`.
- `rig-typesafeai` (new provider) — `src/crig/providers/typesafeai/`.

## Regression corpus

Fixtures seeded in Phase 0 are provider-neutral records consumed by later phase
specs; they are not presented as current Crystal wire compatibility.

| Fixture | Upstream source/test | Contract seeded |
| --- | --- | --- |
| `usage_counter_presence.json` | `Usage` (`Option<u64>` counters) and `tests/` usage mapping | a missing counter is distinct from a zero counter |
| `empty_turn_boundary.json` | `NonEmpty<T>` → `Vec<T>` removal, request-boundary validation | empty turns are rejected at the request boundary, not at construction |
| `wire_decoder_fold.json` | `src/wire.rs` typed decoder/fold | decode is independent of the transport that produced the value |
| `driver_written_identity.json` | `src/driver.rs` (driver alone writes provider, request id, raw) | identity/raw fields are written exactly once |
| `transcript_validator.json` | `src/transcript.rs` + `transcript/validator_tests.rs` | transcript rejection rules for empty and malformed turns |
| `openai_responses_lifecycle.sse` | `tests/openai_responses_websocket.rs`, `tests/streaming_conformance_websocket.rs` | message-phase and reasoning preservation across streamed turns |
| `websocket_handshake_rejection.json` | `tests/websocket_handshake_rejection.rs` | a rejected upgrade retains status, headers, body, and request id |

## Explicitly removed v0.42 compatibility surfaces

These paths existed at v0.42.0 and are deleted at v0.43.0; Crystal must decide
each as port, replace, or documented divergence rather than silently retain or
drop it. The disposition column records the Phase 0 decision; the owning phase
must still produce the implementation/spec evidence before the row is closed.

| Removed upstream surface | Crystal disposition | Owning phase |
| --- | --- | --- |
| `src/wasm_compat.rs` and the WASM-only shims | **Intentional divergence (retain).** Crystal ships no WASM target in scope; `src/crig/wasm_compat.cr` keeps the `WasmCompatSend`/`WasmCompatSync` seams inert so type signatures read like upstream. Not part of the observable `rig-core` contract. | 2 |
| `src/http_client/{mod,multipart,retry,sse}.rs` (transport moved to `rig-reqwest`/`rig-http`) | **Internal divergence.** Crystal keeps `src/crig/http_client/{multipart,retry,sse}` as standard-library-backed internals under `Crig::HttpClient`; a physical split is mechanical and deferred (Phase 12). | 2 / 12 |
| `src/providers/internal/*` adapters (chunk lifecycle, sequence law, SSE transport, tool-call bridge, envelope, anthropic-compatible) folded into the unified wire model | **Partial port / internal divergence.** Crystal keeps `src/crig/providers/internal/{openai_chat_completions_compatible,embedding_compatible,generic_completion_model,model_listing}` as shared adapters; the v0.43 unified wire model supersedes their internal shape but the adapter behavior must stay reachable. | 2 |
| Duplicated tool and error surface in core (upstream #2589) | **Port the removal.** Delete Crystal's duplicated surface while keeping the public entry points upstream retains; track in the curated inventory. | 4 |
| The `llamafile` provider, replaced by `llamacpp` (upstream #2382) | **Ported.** `Crig::Providers::Llamacpp` replaces `Llamafile`; the old module and spec are removed (`spec/crig/providers/llamacpp_spec.cr`). | 7 (done) |
| `NonEmpty<T>` as a public collection type (upstream #2640) | **Replace with ordered `Vec` semantics.** Crystal's `OneOrMany` remains an in-progress compatibility boundary until Phase 1 ports empty-turn validation at the request boundary. | 1 |

## Regression corpus status

The Phase 0 fixtures are seeded under `spec/fixtures/v43/` and consumed by
`spec/crig/v43_phase_0_fixtures_spec.cr`, mirroring the v0.42 corpus:

- `usage_counter_presence.json` — a missing counter is distinct from a reported
  zero.
- `empty_turn_boundary.json` — empty turns are rejected at the request
  boundary, not at construction.
- `wire_decoder_fold.json` — decode is independent of the transport that
  produced the value.
- `driver_written_identity.json` — provider, request id, and raw response are
  written exactly once.
- `transcript_validator.json` — transcript rejection rules for empty and
  malformed turns.
- `openai_responses_lifecycle.sse` — message phase and reasoning preservation
  across streamed turns.
- `websocket_handshake_rejection.json` — a rejected upgrade retains status,
  headers, body, and request id.

These records are provider-neutral seeds for later phase specs; they are not
presented as current Crystal wire compatibility.
