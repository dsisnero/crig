# Next feature: Gemini native Interactions round trips (6B.5)

**Status: not started.** Complete the whole Interactions API family, including
new interactions, stored continuation, streamed resume, public/agent consumers,
portable options, exact original/corpus tests and typed-reader retirement.
Pin: rig-core v0.44.0 (`2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`).

## Resume and existing substrate

Read `../../parity.md`, Phase 6 and the remaining Gemini Phase 9 deferrals in
`../../v44.md`. Run all four baseline gates with an off-volume cache and localhost
access. Preserve unrelated `.env.enc.json` and `shard.lock`. Semantic-search the
provider's own source, read hits and ledger refs, then sweep names before adding
anything. The GenerateContent family is complete in 6B.4; reuse the shared driver,
indexed writer, core native provenance/storage and existing Gemini model facts.
Do not reinstate its retired request/schema/issuer converters.

## Actual seams and pinned behavior

Inspect pinned `providers/gemini/interactions_api/{mod,streaming,history_tests}.rs`,
its nested tests, `options.rs::interactions`, extension tests and `client/gemini.rs`.
Actual port consumers live in `src/crig/providers/gemini/interactions_api.cr`,
`interactions_api/{interactions_wire,interactions_decoder,step,content_delta}.cr`,
`client.cr` and the Interactions client/model adapters found by the source sweep.
The remaining positional helper is now explicitly owned by
`interactions_api/interaction_parts.cr` (`InteractionParts.function_call`);
`GEMINI_RAW_CONTENT_KEY` and the remaining `Gemini::ISSUER` only serve this family.

Adopt native target/preparation and raw indexed decoding/replay through real
public unary/SSE/agent and stored-continuation consumers. Remove affected typed
conversion/slot/issuer/metadata paths with those callers. Follow the pin's
previous-interaction/agent/agent-config option-param ownership, model classification,
resumed bodyless refusals, annotations/citations, every content kind, tool
results (including undeclared tools continuing a stored interaction), mixed output,
partial/failure continuation and streamed/whole agreement. Map the Interactions
portable options separately: its snake_case spelling and supported cells differ
from GenerateContent, so share model facts without sharing an endpoint body.

## Exit evidence and ownership

- Actual HTTP round trips and stored/read-back native history for both new and
  continued interactions; real streamed agent tool feedback and resume cursors.
- All exact original remaining Interactions options/history/stream/extension
  cells and applicable recordings pass on actual protocol paths; no weakened
  assertions or helper-only completion.
- Retired reader/converter evidence, precise inventory rows and all three live
  plans updated; four gates/no-codegen build pass and one detailed atomic commit.

Full-width provider JSON/Usage remains the registered Phase 9 representation
feature. Vertex AI and Gemini gRPC have no local implementations; companion
consumers stay Phase 15 with actual upstream refs and required native specs.
The shared route-sensitive GenerateContent option policy is implemented, which
alone does not claim either SDK consumer. Core storage/provider-reader signoff
remains 6C after any other live public family is reconciled.
