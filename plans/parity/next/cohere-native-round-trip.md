# Cohere native Chat round trip (6B.1)

**Status: complete — 2026-12-02.** One API-family feature in Phase 6, also
closing the Cohere Chat obligations in Phase 10. The other families and the
Phase 6 provider-reader/core-storage signoff remain open.
Pin: rig-core v0.44.0 (`2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`).
Next: [Ollama native Chat round trip](ollama-native-round-trip.md).

## Delivered contract

`CohereChat` defaults to Compatibility and supports explicit Native and Auto
(document-driven native) routing. `NativeChat` owns native `/v2/chat` preparation,
FinalBody request encoding and raw indexed decoding. Both routes share one public
`CompletionModel` driver. Options, tools, media, documents, raw precedence,
strict settings and stored/redacted route settings follow the pinned API.

Native unary/SSE decoding retains text/thinking/opaque blocks, tool plans as
reasoning, interleaved calls and raw malformed arguments, citation attachment,
terminal/error facts, usage and separately billed catalog cost. Saved actual
responses replay native items or canonical history when the API/provenance
changes. Actual public HTTP and agent tool turns exercise the next request.
Observation and reassembly retain the route-specific contract.

Retired: typed `completion.cr`, `streaming.cr`, old `wire/chat.cr` and their
slot/issuer/parser consumers; duplicate billing DTO; six removed model constants.
Examples and existing public assertions migrate in the same feature. Embeddings,
image embeddings and reranking retain their own independent API and coverage.

## Source and evidence

Pinned `providers/cohere/{chat,streaming,history_tests,wire}.rs` and their
`chat/tests.rs`, `streaming/tests.rs`, `wire/tests.rs`, `extension/tests.rs` are
the source. The semantic pre-implementation sweep found existing behavior to
replace; no second legacy decoder is retained.

Production: `src/crig/providers/cohere/{cohere_chat,native_chat,completion_model}.cr`,
`wire/{native_body,native_assistant,native_replay_target,routed_replay_target,
chat_decoder,chat_citations,chat_fields,chat_projection,cohere_decoder}.cr` and the
shared OpenAI COHERE dialect. The exact ledger rows name their evidence files.

Evidence under `spec/crig/providers/cohere/`: native request/media/decoder/
round-trip cases, actual `native_public_spec.cr`, observation, errors, options,
config storage, history and all three original extension cells. The recorded
reply suite inventories all 23 Cohere recordings and runs the 19 applicable Chat
recordings; four embedding recordings remain with their owning API suites.
Shared option/raw-parity/catalog/source guards remain enabled. Serde exceptions
name only exact raw classifier, stored configuration and observational sites;
the guard itself is unchanged.

Fifty-four missing rows close: 3,441 ported / 167 intentional divergences /
458 missing of 4,066; triage ceiling 453. No new intentional divergence.
Full-width provider numeric handling is explicitly deferred in Phase 9 with
upstream sources, current stand-ins and the specs to keep green. It covers
Cohere usage/cost/citation offsets and UInt64 seed handling; these are not claimed
as full-width conformance by the Chat feature.

## Verification

All four gates and no-codegen build pass: 717 lint files, 5,366 examples,
4,066 inventory rows. Focused Cohere/serde/trace/options checks: 179 examples,
all green. Verification record: `temp/verification/cohere-gates-2026-12-02.log`.
Chiasmus dead-code analysis was run over production provider/driver files;
its generic method-name candidates include public/interface entry points.
Native encoding, decoding and replay are exercised by actual public HTTP tests,
not only helper-level assertions.
