# Next feature: Anthropic Messages indexed native decoder and citations

**Status: not started.** Phase 6 slice 34, after native target/encoding slice 33.
Read `plans/parity.md` first; preserve unrelated `.env.enc.json` and `shard.lock`.
Pin: rig-core v0.44.0 (`2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`).
Run all four baseline gates with `CRYSTAL_CACHE_DIR=/private/tmp/crig-gate-cache`;
HTTP tests need localhost. Do not overlap compiles in that cache.

Read pinned `providers/anthropic/streaming.rs` and its tests, completion/tests.rs
and wire/tests.rs. Sweep with chiasmus over Anthropic source + indexed writer;
read hits and every ledger crystal_ref before writing. The current actual
Messages decoder is `src/crig/providers/anthropic/wire/messages_decoder.cr`, a
legacy slot/typed-event writer using `streaming.cr` and `completion.cr`; replace
that path, rather than adding a second native decoder. Shared indexed
`operation/turn/indexed.cr`, `wire/out/indexed.cr`, canonical citations and
fold-owned Origin/StopReason are already in use on Chat/Responses.

Every configured Messages wire now uses `MessagesReplayTarget`, `MessagesBody`,
`MessagesContent`, `MessagesHistory` and `MessagesCache`. Native targets apply
provenance/context, media, caller identity, legal foreign IDs, hosted pairing and
system rules; encoding preserves native items and stale caller identity, lifts
container state and follows FinalBody precedence. Keep these helpers as the one
encoder, and all 22 `wire/native_*_spec.cr` cases green. `Messages#provider` is the
configuration, so the replay protocol uses an adapter, like Chat/Responses.

Port original decoder tests red first, through configured drivers in both modes:
whole/start/delta/stop native lifecycle; text/citations; signed, redacted and
unsigned thinking; tool input fragments/repair, object input and idless calls;
hosted opaque/server tools/container; response model/ID/stop/usage facts and
partial/incomplete/error behavior. Reuse canonical WireCitation/Span helpers;
keep provider raw items intact and use only the pin's justified offset unit.
Preserve document/reassembler equivalence and unknown finish policy. Leading
fallback versus mid-output refusal is registered in Phase 10; consume it when
this decoder owns the behavior.

The full original `unsigned_thinking_keeps_its_item_only_where_the_dialect_takes_it`
is still missing. Moonshot's `unsigned_thinking=true` quirk is not yet present;
add it with the decoder's real policy, preserving native unsigned thinking on
Moonshot and canonical text on Anthropic. Synthetic native attachments in slice
33 do not sign off this cell, container/runtime history or source adoption guards.
The original folded-turn call/container/hosted/blank-history cells still need
actual decode-to-replay evidence. Keep all 14 Chat history cells/four hard cases,
nine Responses history cells, citations and full-width stored history green.

Portable Anthropic option mapping and retirement of the public typed
CompletionModel/StreamingCompletionModel/request/content/cache converters remain
registered in Phase 10 with their exact consumers/specs; do not reintroduce them
on the configured wire. Keep both global adoption guards open until all their
provider/source conditions are true. Finish the four gates + no-codegen build,
refresh exact ledger rows/all three live plans and the next bounded handoff,
then commit one atomic feature.
