# v0.42.0 Phase 0 — Delta triage and regression corpus

**Upstream baseline:** `68b4eabb8c9cf749ca73c917b9306e97fb0eda24` (v0.41.0)
→ `d5a34986a1ad57f1e9c5984b82f8d7438ffc717e` (v0.42.0).

## Method and disposition

The exact `rig-core` file delta has 163 paths. It was obtained with
`git diff --name-status` using a temporary copy of the vendor Git metadata
that excludes macOS `._*` metadata files; those files make Git's index reader
and the upstream adoption test interpret resource-fork metadata as source.
The checked-in, exhaustive result is
[`plans/inventory/v42_delta_triage.tsv`](./inventory/v42_delta_triage.tsv).
Every row has exactly one later implementation phase; this triage never marks
an unported behavior as ported.

| Assigned phase | Changed paths | Source-file-sized queue |
| --- | ---: | --- |
| 1 — completion/message | 6 | `completion/{message,request}.rs`, removed `one_or_many.rs`, public exports, completion fixtures |
| 2 — response normalization | 4 | completion client/model, memory, internal completion send |
| 3 — streaming grammar | 19 | `streaming/{identity,parts,mod}.rs`, removed facade, conformance corpus, lifecycle helper, identity compile tests |
| 4 — transport/error fidelity | 11 | HTTP/SSE, provider response, JSON/error helpers, shared SSE wire/envelope helpers |
| 5 — agent/runtime | 2 | `tool/{output,result}.rs` |
| 6 — OpenAI-compatible | 29 | OpenAI/Responses/WebSocket, OpenRouter, xAI, Azure, ChatGPT, shared OpenAI adapter |
| 7 — Anthropic/Gemini | 12 | Anthropic-compatible plus Gemini client, completion, streaming, interactions, listing, transcription |
| 8 — remaining providers | 36 | Cohere, Copilot, Mistral, Groq, Ollama, Together, and compatible-provider helpers |
| 9 — model/media transport | 10 | audio/image/transcription roots, media/listing helpers, listing warning corpus |
| 10 — embeddings/loaders/vector stores | 14 | embeddings, loaders, vector store, Doubleword, VoyageAI |
| 11 — Venice | 7 | all new Venice source files |
| 12 — telemetry | 4 | telemetry, tracing isolation/capture, macro hygiene |
| 13 — reconciliation/release | 9 | release docs/metadata, parity driver, serde policy, fixture harness |

The table is derived directly from the 163 rows, rather than estimating from
directory size. The phase count is intentionally a planning measure: current
Crystal parity status remains in `rust_port_inventory.tsv`; a `missing` row is
an explicit future implementation obligation, not a Phase 0 failure.

## Regression corpus

`spec/crig/v42_phase_0_fixtures_spec.cr` consumes the following minimal,
provider-neutral records. They are source fixtures for later phase specs and
are not presented as current Crystal wire compatibility.

| Fixture | Upstream source/test | Contract seeded |
| --- | --- | --- |
| `assistant_content_tagged.json` | `src/completion/message.rs` `AssistantContent` and `empty_params_canonicalize_to_none_in_both_serde_directions` | current assistant blocks require `type`; provider extras live in `additional_params` |
| `assistant_content_legacy_untagged.json` | `src/completion/message.rs` migration comment | persisted v0.41 tagless assistant text needs migration; it has no implicit current-schema fallback |
| `response_and_tool_identities.json` | `src/completion/message.rs` `ToolCallId`/`ProviderCallId`; `src/completion/request.rs` `ResponseIdentity` | internal call, provider call, item, message, response, and transport IDs are distinct axes |
| `openai_responses_lifecycle.sse` | `src/test_utils/streaming_conformance.rs` Responses fixture | valid call start/delta/end sequence and a known-but-schema-defective frame must remain distinguishable |
| `openai_websocket_rejection.json` | `src/providers/openai/responses_api/websocket.rs` `websocket_provider_error_preserves_status_body_and_request_id` | a rejected upgrade is an HTTP response retaining status, request ID, headers, and body |

## Explicitly removed v0.41 compatibility paths

- Assistant content is internally tagged; a bare `{ "text": ... }` assistant
  block is no longer current-schema data.
- Block extras are named `additional_params`, canonicalize empty objects to
  absence, and do not silently capture arbitrary flattened fields.
- The old `call_id` lift is removed: provider provenance is the nested
  `provider` identity and a current wire round trip must not invent it.
- `OneOrMany` is removed upstream in favor of ordered `Vec` collections.
- `CompletionRequest::preamble` is removed upstream; the leading system
  message is the canonical preamble location.

Crystal retains its public `OneOrMany` and legacy message surfaces temporarily
as an intentional **in-progress compatibility boundary**. Their removal or
explicit divergence decision belongs to Phase 1; this record prevents that
choice from being hidden by the Phase 0 fixture work.
