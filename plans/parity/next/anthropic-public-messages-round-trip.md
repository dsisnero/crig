# Next feature: Anthropic public Messages round trip (6B.3)

**Status: not started.** Complete one public API-family adoption feature,
including actual consumers, options/cache policy, original tests and retirement.
Read `../../parity.md`, `../feature-chunks.md` and the Phase 6 and Phase 10
Anthropic deferrals in `../../v44.md`. Preserve unrelated `.env.enc.json` and
`shard.lock`. Pin: rig-core v0.44.0
(`2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`).

## Deliverable and existing implementation

Configured Messages already has native target/preparation/body and indexed
unary/SSE decoding on all five adopted dialects (slices 33–34). Adopt that same
implementation through the public completion models, agents and wrappers; retire
the typed request/reply/cache/content conversion and old streamed reader with
those real callers. Do not implement a second target, encoder, decoder or writer.
Finish portable generation options/cache policy and the outstanding original
extension/API/corpus assertions required to make this whole family usable.
Neither the full Phase 10 nor 6C's global provider-reader/storage signoff is
implied by this feature. Separate numeric width work remains Phase 9.

## First actions and exact files

Run all four baseline gates with localhost access and an off-volume cache.
Sweep Messages behavior semantically, then endpoint/type names with `rg`, and
read every affected ledger ref. Inspect pinned `providers/anthropic/`:
`completion.rs`, `streaming.rs`, `options.rs`, `modality.rs`, `history_tests.rs`,
`wire.rs`, `extension/tests.rs`, native document modules and their nearest tests.
Read the actual `client/anthropic.rs` and any wrapper clients which share its
public model before changing public constructors. The pin decides default
options, strict tools, cache markers, static prefixes, task budgets and container
history/typed replacement precedence.

Current production seams: `src/crig/providers/anthropic/{client,completion,
streaming,config,extension}.cr`; native `wire/{messages,messages_body,
messages_content,messages_history,messages_replay_target,messages_cache,
messages_decoder,messages_projection}.cr`; shared prepared request/driver/history
and the adopted dialect registry. Use `rg` to find actual converter consumers and
Messages-based wrappers, including MiniMax/Z.AI and public streaming call sites.
Keep completed native container/caller/hosted/unsigned-thinking/citation and
original history coverage; do not replace these with narrower helper tests.

## Complete-family exit evidence

- Actual public unary/streamed HTTP -> ordered fold -> saved/read-back history ->
  next prepared request, plus a real agent tool feedback round trip and partial/
  failure continuation. Exercise actual wrapper/dialect consumers affected.
- Correct portable options/cache mapping through the real encoders, with exact
  refusal/precedence rules and reserved-leaf checks. Finish the two registered
  extension cells for container replacement and merged output task budget.
- Original request/media/history/error/observation/corpus assertions stay green;
  run all applicable recordings on their real configured/public protocol paths.
- Delete affected legacy typed/issuer/slot/converter paths and migrate consumers
  in the same feature. Re-point the three retired Anthropic model constants
  named by Guarantee 4 if public catalog adoption requires their migration.
- Reconcile exact ledger rows and all live plans; register any real remaining
  dependency with its source, stand-in and required specs; pass four gates and
  no-codegen build; commit one detailed atomic `port:` feature.
