# Ollama native/Compatibility Chat round trips (6B.2)

**Status: complete — 2026-12-02.**
One API-family feature in Phase 6, closing the Ollama Chat/public-client
obligations in Phases 10/11. Independent embedding/model-listing reconciliation
and the global Phase 6 provider-reader/core-storage signoff remain open.
Pin: rig-core v0.44.0 (`2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`).
Next: [Anthropic public Messages](anthropic-public-messages-round-trip.md).

## Delivered contract and retirement

The public client defaults to the shared OpenAI-compatible `/v1/chat/completions`
wire and exposes native `/api/chat` explicitly. Both APIs use the same generic
`ChatModel(W)` public adapter over the core driver. Optional daemon settings and
bearer credentials apply to both; default construction is unauthenticated local.
Stored native/Compatibility configurations preserve routes and redact secrets.

Native preparation and history/media policy, FinalBody / RawAt.split encoding,
portable/provider options, tools, output-schema deferral, documents and raw
precedence no longer call the old typed body builder. The raw indexed decoder
reads optional facts leniently, retains tool items and IDs, streams leading inline
thinking incrementally, supports explicit native thinking and preserves model,
usage/cache counts, finish/errors and observation. Reassembly remains one owner
of the complete native document, including error and cut-stream raw history.

Removed Chat types: OllamaCompletionRequest, provider Message/Function/ToolCall/
ToolDefinition/content DTOs, CompletionResponse/StreamingCompletionResponse,
slot/issuer decoder paths and the Nothing-based client credential builder.
Existing examples and assertions migrate with the public callers. Independent
embedding/listing types are moved intact into their own files; their remaining
public adapter/ledger work stays explicitly owned by Phase 10.

Pinned behavior replaces obsolete assertions: arbitrary raw `think` is sent
unchanged; only a leading `<think>` starts inline reasoning, regardless of model
name; locally minted call IDs are spelled on both call and result. Failed turns
are skipped; explicit continuations retain canonical partials under their origin.

## Sources and evidence

Pinned `providers/ollama/{chat,streaming,history_tests,wire}.rs`, their tests,
`streaming/document.rs`, `extension/tests.rs`, `client/ollama.rs` and shared
OpenAI `options.rs`/Chat request tests are the contract. A semantic sweep found
the old builder and decoder before implementation; both are replaced in place.

Production: `src/crig/providers/ollama/{client,client_builder,chat_model,config}.cr`,
`wire/{chat,chat_body,chat_assistant,chat_target,chat_options,chat_decoder,
chat_record,inline_thinking,chat_projection,chat_document}.cr` and the shared
OpenAI OLLAMA dialect. Public HTTP/agent tests, native request/decoder/original
history/media cases, both-route option matrix, stored configs, projection,
terminal errors/partials and extension cells live under the mirrored specs.

The recorded suite inventories all 26 pinned Ollama recordings and decodes all
25 applicable native or `/v1` Chat recordings (47 interactions), checking saved history and native
call replay. Four original unary/streamed raw parity pairs now run; only the
pin's exact generated-word/timing/count exclusions are applied. Classifier and
observational serde exceptions are precise; the source guard is unchanged.

Thirty-six exact missing rows close: 3,477 ported / 167 intentional divergences /
422 missing of 4,066; triage ceiling 417. No new intentional divergence. Full-width
raw/provider/Usage/seed representation is explicitly registered in Phase 9 with
upstream sources, current stand-ins and required regression specs.

## Verification

All four gates and no-codegen build pass: 732 lint files, 5,415 examples,
4,066 inventory rows. Expanded family/options/raw-parity/serde/trace checks:
266 examples green before the last exact restatement/Unicode/environment/partial
additions; the final focused family/catalog/ledger suite passed 155 examples.
Production Chiasmus dead-code analysis completed; generic/public/interface method
candidates were checked against public driver construction and actual HTTP/agent
coverage. The full source guards retain their existing scope.
Logs: `temp/verification/ollama-gates-2026-12-02.log` and
`temp/verification/ollama-build-2026-12-02.log` (ignored local artifacts).
The known unrelated OpenRouter closed-server fiber race printed stderr while
all tests and the full process passed; inventory's local Ruby gem extension
warnings did not affect its successful check.
