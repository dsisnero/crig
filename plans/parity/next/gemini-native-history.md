# Next feature: Gemini GenerateContent native history target and request encoding

**Status: complete (2026-11-30).** Native configured request encoding landed in
Phase 6 slice 35. Next: [Gemini native decoder](gemini-native-decoder.md).

The recipe below is retained as the completed slice scope. Phase 6 slice 35, after Messages native decoding slice 34.
Read `plans/parity.md` first. Preserve unrelated `.env.enc.json` and `shard.lock`.
Pin: rig-core v0.44.0 (`2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`).
## Reset checkpoint and first actions

Previous feature: `622d7c4` (Messages native decoding/citations), fully committed.
No source edits or background checks are pending. Only unrelated `.env.enc.json`
and `shard.lock` edits remain. Last verified: **694 lint files, 5,248 examples,
4,066 inventory rows; no-codegen build green**. Inventory: 3,321 ported /
168 divergences / 577 missing; triage ceiling 549. Temporary logs are optional
and may disappear on reset; the committed plans and inventory are authoritative.

1. Read `plans/parity.md`, then this handoff and only Phase 6's relevant item in
   `plans/v44.md`. Confirm status and the pinned submodule; do not re-plan from
   git history or the first unchecked checklist leaf.
2. Run the baseline gates (localhost access required):

   ```bash
   make format
   CRYSTAL_CACHE_DIR=/private/tmp/crig-gate-cache make lint test
   make inventory
   ```

   Never overlap compiles in the same cache. Keep it off the external volume.
3. Repeat the scoped semantic sweep below, open the hits and every ledger ref,
   and trace configured callers before choosing new types or tests.
4. First red proof: the configured GenerateContent descriptor must expose a
   native replay target. Then characterize native request replay/ID/system rules
   through actual prepared driver captures in unary and streaming modes.

## Files and request-side tests to open first

- Port entry: `src/crig/providers/gemini/wire/generate_content.cr`
  (`describe`, `encode`, `with_thought_replay`).
- Existing behavior: `src/crig/providers/gemini/completion.cr`
  (`Part.from_assistant_content`, `create_request_body`), plus all actual callers.
- Existing specs to reuse/migrate: `spec/crig/providers/gemini/wire/{generate_content,wire_storage}_spec.cr`
  and `spec/crig/providers/gemini/{thought_replay,text_signature,tool_result_replay,cached_content_request}_spec.cr`.
- Pinned tests: `vendor/rig/crates/rig-core/src/providers/gemini/completion/tests.rs`.
  Start by checking `canonical_blocks_rebuild_as_pi_rebuilds_them`,
  `call_ids_follow_the_models_that_take_them`,
  `a_request_model_override_decides_call_id_normalization`,
  `current_turn_replay_drops_only_finished_signatures` and
  `a_later_system_message_folds_into_the_instruction` against existing evidence.
  Do not duplicate a cell already ported under another name.
- Shared contracts: `src/crig/completion/{preparation,history}.cr`,
  `completion/history/replay_target.cr`, `completion/options/final_body.cr` and
  `providers/internal/wire_ids.cr`. Chat/Responses/Messages targets show the
  adapter pattern needed when `provider` already returns a configuration.

## Scope and completion boundary

Read pinned `providers/gemini/completion.rs::GenerateContent`, its Wire and
ReplayTarget implementations, `request_body`, `base`, `assistant_part`,
`declares_tools`, media/ID rules and the nearest completion/history tests. The
GenerateContent target owns catalog/model media policy, legal/version-dependent
IDs, `/functionCall/id`, leading system placement and cached declarations.
Keep ThoughtReplay::All/CurrentTurn, explicit cached content and raw precedence
exactly as the pin states them. Portable option mapping stays in Phase 9 unless
this slice needs it; no option may be silently dropped.

Sweep chiasmus over Gemini + shared history and read hits/ledger crystal_refs.
The slice 34 handoff sweep found `wire/generate_content.cr::with_thought_replay`,
`completion.cr::Part.from_assistant_content` and `create_request_body` (2038).
No native ReplayTarget is named by GenerateContent#describe. Actual encode
still calls `Gemini.create_request_body(request)`, which uses issuer replay and
typed GenerateContentRequest/Content/Part conversion. Replace the actual wire
path, rather than adding a second encoder or dialect allowlist. Register any
remaining public typed consumers' retirement in Phase 9 with upstream source,
stand-in and green specs. Do not claim source adoption guards from helper tests.

Shared native lifecycle/history preparation, WireIds, FinalBody, indexed Out and
canonical citations already serve Chat, Responses and Messages. Preserve native
items while valid and canonical fallback for foreign/stale/failed origins;
cover calls/results/IDs, signatures on reasoning/text/calls, images/media,
context/system instructions, cached tools, raw overrides and both configured
request modes with captures. Routed/Vertex/Interactions consumers need explicit
ownership: read the actual callers and ledger, and register bounded follow-ups
rather than silently preserve old interfaces. Do not infer their coverage from
the direct GenerateContent wire.

Messages now has a raw indexed native decoder on all five dialects, including
Moonshot unsigned thinking, citations, hosted/container items and strict terminal
handling. Keep its 26 new native cases (plus the 22 encoder cases), document
parity and capture tests green, alongside all 14 Chat history/four hard cases,
nine Responses history cells and full-width stored citation tests. Both global
adoption guards stay open while any legacy consumer remains.

Finish all four gates + no-codegen build; update exact ledger evidence/all three
live plans and the next bounded handoff. Commit the complete feature atomically
before starting another one.
