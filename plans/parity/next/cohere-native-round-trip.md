# Next feature: Cohere native Chat round trip (6B.1)

**Status: not started.** First complete API-family feature in chunk 6B.
Read `plans/parity.md` and `../feature-chunks.md`. Preserve unrelated
`.env.enc.json` and `shard.lock`. Pin: rig-core v0.44.0
(`2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`).

## Deliverable and size

A public Cohere model prepares and sends native Chat history, decodes unary and
streamed replies through the indexed fold, and replays its actual decoded tool,
media, citation and error turns on the next request. Complete target/preparation,
request encoding, both reply modes, consumer migration, obsolete-path retirement
and exact original/recorded tests together. Do not stop after a target helper,
request-only tests, decoder-only tests or a ledger cleanup.

This is Phase 6 native adoption with Cohere's family contract registered in
Phase 10. Update both entries as behavior lands; do not activate or sign off the
other families or the entire Phase 10. Later complete 6B families include Ollama
native Chat and remaining public/native protocol consumers found by the sweep.

## Source and first actions

Run the four baseline gates with localhost mock access and
`CRYSTAL_CACHE_DIR=/private/tmp/crig-gate-cache`. Never overlap compiles in one
cache. Sweep Cohere behavior using semantic search, then open every ledger ref.

Read pinned `vendor/rig/crates/rig-core/src/providers/cohere/`:
`chat.rs`, `streaming.rs`, `history_tests.rs`, `wire.rs`, their document modules
and `chat/tests.rs`, `streaming/tests.rs`, `wire/tests.rs`, `extension/tests.rs`.
The tree decides the native route and compatibility route contracts; do not infer
them from the old typed model. Read the Phase 10 checklist and deferred entries
in `plans/v44.md` for all owning obligations before changing public interfaces.

Current files to inspect: `src/crig/providers/cohere/{client,config,completion,
streaming,extension}.cr`, `wire/{chat,chat_document,routed_document,frame_shape}.cr`,
the shared prepared-request/history/identity code and every Cohere spec. The
public streamed model already returns its core driver stream after 6A; that alone
does not establish native decoding or replay for the protocol. Replace existing
behavior in place; do not add a second client, encoder, decoder or writer.

## Completion criteria

- Public constructors/model routes use the pinned contract; generation/provider
  options, raw precedence, tools, system/documents/media and extras retain the
  original assertions and applicable recorded acceptance corpus.
- Actual unary and streamed HTTP driver captures decode native content and
  preserve origin, ordered blocks, identities, terminal/error facts and usage.
- Second-turn requests replay current items and safely rebuild edited, foreign,
  failed or partial turns; original history/media/tool/citation cells pass.
- Migrate the affected typed/provider/slot/issuer/positional readers and their
  callers in this feature, retaining no compatibility branch for retired APIs.
  Keep unrelated embedding/rerank/image-embedding behavior green.
- Retain 6A native public stream, tool commit, rollback, malformed feedback,
  durable run continuation and runtime adoption guard coverage. The global
  provider-reader guard remains 6C signoff after all its remaining adopters.
- Finish all four gates, no-codegen build, exact ledger updates, all live plans,
  explicit deferrals for real remaining dependencies and one atomic feature commit.
