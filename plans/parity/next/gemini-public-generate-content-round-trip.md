# Next feature: Gemini public GenerateContent round trips (6B.4)

**Status: not started.** Complete one whole public API-family feature, including
Gemini and Vertex consumers, generation options, original/corpus assertions and
affected typed-reader retirement. Read `../../parity.md`, `../feature-chunks.md`
and Phase 9's registered Gemini consumers in `../../v44.md`. Preserve unrelated
`.env.enc.json` and `shard.lock`. Pin: rig-core v0.44.0
(`2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`).

## Existing implementation and deliverable

Configured native GenerateContent preparation/body/indexed decoding and native
history already landed in Phase 6 slices 35–36. Adopt those same mechanisms in
real public Gemini/Vertex unary and streaming models, agents and saved-history
consumers. Finish the portable options needed by this family, original extension
precedence and applicable recordings in the same feature. Delete the affected
legacy body/content/issuer/slot/response readers with their actual callers.
Do not add a second implementation or stop after one helper/test batch.

## First actions and exact seams

Run the four baseline gates with localhost access and off-volume caches. Sweep
behavior semantically, then names/endpoints; read each ledger reference before
implementing. Inspect the pinned `providers/gemini/{completion,streaming,options,
modality,wire}.rs`, their tests, native history tests and `client/gemini.rs`, plus
Vertex wrappers. Production seams include
`src/crig/providers/gemini/{client,completion,streaming,config,extension}.cr`,
`gemini/wire/` and `src/crig/providers/vertexai/`; locate actual public consumers
and inspect existing native specs before changing types.

## Exit evidence and boundaries

- Actual public unary/SSE HTTP -> indexed fold -> saved/read-back history -> next
  prepared request on Gemini and affected Vertex routes; real agent tool feedback,
  media/signatures/citations/errors and explicit partial continuation.
- Complete verified generation-option answers, refusal and raw/typed precedence
  on this protocol; flip the actual option-matrix row. Preserve original tests
  and run every applicable pinned recording through its real decoder.
- Delete replaced readers/DTOs/converters, reconcile exact ledger rows and update
  all live plans; register real remaining dependencies with source/stand-in/spec.
- Four gates, no-codegen build, final review and one atomic detailed `port:` commit.

Interactions is a distinct remaining API family (6B.5); do not silently count its
public readers as migrated. Full-width provider JSON/Usage remains the explicitly
registered Phase 9 representation feature. Core storage/provider-reader global
signoff remains 6C. Reconcile any other live provider family before that signoff.
