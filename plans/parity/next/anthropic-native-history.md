# Next feature: Anthropic Messages native history target and request encoding

**Status: complete (2026-11-30).** Phase 6 slice 33. Next work is
[Messages indexed native decoder/citations](anthropic-native-decoder.md).
The checklist below records this bounded feature, after stored-history slice 32.
Read `plans/parity.md` first. Run the four baseline gates with
`CRYSTAL_CACHE_DIR=/private/tmp/crig-gate-cache`; HTTP tests need localhost.
Preserve unrelated `.env.enc.json` and `shard.lock`.
Pin: rig-core v0.44.0 (`2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`).

Read pinned `providers/anthropic/wire.rs::impl ReplayTarget for Messages` and
`Wire::{describe,encode}`, then `completion.rs::{body,base,assistant_part}` and
nearest completion/wire tests. The target owns provenance, accepts/encodes media,
ID spelling, caller identity, later system placement, context binding and replay
rules for native, stale, foreign and failed blocks. Each configured Messages
dialect/model must follow its pinned policy, including unsigned thinking.

Sweep with chiasmus scoped to Anthropic source and shared history helpers; then
read hits and every ledger crystal_ref. The slice 32 sweep found no native target
on `src/crig/providers/anthropic/wire/messages.cr`: encode still calls
`AnthropicCompletionRequest.from_params(AnthropicRequestParams.new(...))` via
its request builder. Source is in `providers/anthropic/{completion,wire/messages}.cr`;
the shared `completion/history` adapter, preparation, native lifecycle and
`providers/internal/wire_ids.cr` are already implemented. Replace the actual
request conversion in the same slice; do not add a second Messages encoder or
provider allowlist. Keep public typed consumers' retirement registered with
concrete callers and green specs if their owning provider phase follows later.

Write characterization/request parity specs red first, then verify real
configured-driver request captures for both modes and all affected dialects.
Cover same/foreign/stale/failed origin, context/model changes, calls and caller
identity/results, legal IDs, reasoning/native/opaque content, media rules,
system placement and raw precedence. Preserve existing beta/header/default
max_tokens/tool-streaming behavior. Portable option mapping remains Phase 10
work unless it is required by this feature; no field may be silently dropped.

The current Messages decoder is still the legacy slot writer at
`wire/messages_decoder.cr`; its native/citation migration follows. Synthetic
native fixtures can test the target API but cannot sign off original end-to-end
unsigned-thinking/runtime/history or source adoption guard rows. Keep current
Messages fold/document/capture specs, all 14 Chat history cells/four hard cases,
nine Responses history cells, canonical citations and stored-history tests green.
Register any bounded follow-up in its owning phase with source/stand-in/specs.

Finish all four gates and no-codegen build, update exact ledger evidence and all
three live plans, keep parity.md under 200 lines / 16 KB, and commit atomically
before the next feature.
