# Next feature: Ollama native Chat round trip (6B.2)

**Status: not started.** Complete one API-family feature; do not split request,
decoder, public API and retirement into separate work stages. Read
`../../parity.md`, `../feature-chunks.md` and Phase 10's Ollama obligations in
`../../v44.md`. Preserve unrelated `.env.enc.json` and `shard.lock`.
Pin: rig-core v0.44.0 (`2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`).

## Deliverable

Public Ollama clients expose the pinned default OpenAI-compatible `/v1` completion
and explicit native `/api/chat` completion. Native preparation, request encoding,
unary/NDJSON decode and actual saved history replay share the core fold. Complete
options, inline thinking, tools/media/errors, public consumer migration and
obsolete typed/slot/issuer retirement together. The shared OLLAMA Chat dialect
already exists (slice 31); adopt it rather than creating another implementation.
This closes applicable Phase 6 and Phase 10/11 family obligations, without claiming
those entire later phases or 6C's global storage/provider-reader signoff.

## Sweep and source

Run four baseline gates with localhost mock access and an off-volume cache.
Sweep semantically scoped to Ollama, then endpoint/type names with `rg`; read all
ledger refs before adding types. Read pinned `providers/ollama/{chat,streaming,
history_tests,wire,extension}.rs`, their `chat/tests.rs`, `streaming/tests.rs`,
`wire/tests.rs`, `extension/tests.rs`, and `streaming/document.rs`. The pinned
`wire.rs::completion` defaults to `/v1`; `native_completion` returns native Chat.
Inspect the public client module as well as these config helpers.

Current stand-ins: `src/crig/providers/ollama.cr`,
`ollama/{config,extension}.cr`, `ollama/wire/{chat,chat_decoder,chat_document}.cr`;
shared OpenAI Chat target/body/decoder and dialect registry; shared prepared
request/history/IDs; `spec/crig/providers/ollama/` and its referenced recordings.
The current local config returns native `Wire::Chat` from `completion`; migrate
actual public callers to the pinned surface in this same feature. Keep embedding
and model-listing wires green. Reconcile existing deferred Ollama builder,
extension and issuer work against the implementation before planning replacements.

## Exit evidence

- Actual unary and streaming HTTP captures on both APIs, including auth, route,
  options/think/max-tokens/raw precedence/tool schema and provider extras.
- Native ordered text/thinking/tool/opaque/error/usage facts through the indexed
  fold; original tests and every applicable recorded acceptance case, without
  weakening assertions or silently accepting malformed known fields.
- Actual decoded response -> saved/read-back history -> next prepared request,
  including native/current, edited/foreign/failed/partial turns, tool identity,
  inline thinking and media; real public/agent tool feedback where applicable.
- Retire the old typed request/reply/slot/issuer readers and migrate their real
  consumers. Keep 6A runtime, core native storage and other provider suites green.
- Exact ledger evidence, all live plans, registered remaining dependencies,
  four gates and no-codegen build, then one detailed atomic `port:` commit.
