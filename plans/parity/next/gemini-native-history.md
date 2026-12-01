# Next feature: Gemini GenerateContent native history target and request encoding

**Status: not started.** Phase 6 slice 35, after Messages native decoding slice 34.
Read `plans/parity.md` first. Preserve unrelated `.env.enc.json` and `shard.lock`.
Pin: rig-core v0.44.0 (`2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`).
Run all four baseline gates with `CRYSTAL_CACHE_DIR=/private/tmp/crig-gate-cache`;
HTTP tests require localhost. Never overlap compiles in the same cache.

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
