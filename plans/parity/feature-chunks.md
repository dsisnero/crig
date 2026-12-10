# Feature-sized execution plan

**Status: active — revised 2026-12-01 at the user's request.**
Read `../parity.md` first. This file groups the remaining work; `../v44.md`
retains the detailed contracts, upstream references and deferral ownership.
Completed slices 1–38 remain historical evidence, not a template for work size.

## Execution unit

A chunk delivers a working capability across implementation, real consumers,
original upstream tests, obsolete-path retirement and parity evidence. A small
batch of tests, a helper, a ledger reconciliation or one half of an encode/decode
round trip is a checkpoint inside that feature. Finish the enclosing feature
before ending an ordinary `continue` turn or calling it landed.

Use one atomic feature commit per completed chunk, as AGENTS.md requires.
Do not split merely because a few original tests pass or a ledger count drops.
Split only at an independently usable capability or a real dependency boundary;
record the remaining scope and completion criteria before proceeding. If a
session is interrupted, resume the same chunk from its checkpoint. Do not create
a smaller next feature from the unfinished checklist.

The phase numbers and upstream ownership stay intact. Integration needed to make
a phase's feature work belongs with that feature, even when a later phase's
backlog also names the shared component. Update both references; do not claim the
whole later phase complete. Preserve the cumulative Phases 1–6 prerequisite.

## Phase 6: finish native completion end to end

| Chunk | Scope to complete together | Completion evidence |
| --- | --- | --- |
| **6A — Native completion streams and history** (complete 2026-12-01) | Remaining opaque/restatement/read-back originals; native blocks and unknown items through public streams; malformed tool input and feedback; agent streaming, continuation and rollback from folded turns; replace the affected legacy assembly path | Actual model/agent stream-to-history round trips, interruption/error recovery, exact original tests and `runtime_turns_come_from_folds`; gates and updated ledger/consumer evidence |
| **6B — Remaining native provider round trips** (complete through 6B.5: Cohere, Ollama, Anthropic Messages and both Gemini protocols) | Audit every still-active Phase 6 provider reader and preparation caller; complete each remaining protocol's target, request encoding, native unary/streamed decode and replay as a whole adoption feature, migrating its actual consumers | Real requests and decoded second-turn history in both modes, native/canonical/media/error cases; retire duplicate readers and positional planning for migrated consumers |
| **6C — Canonical history storage and Phase 6 signoff** (complete 2026-12-04: 6C.1 storage/identity, 6C.2 native socket/message-id, 6D structured output + transcript/history helpers) | Finish core native message/response serde and identity migration, remove obsolete issuer/metadata/positional paths once their consumers migrate, reconcile remaining Phase 6 debt and enable the provider-reader guard | Stored native history round trips, exact public API and original corpus assertions, both global adoption guards passing without hiding live readers, full phase exit audit |

6B is a family of substantial protocol features: do one complete remaining API
family at a time, not a target-only commit followed by a decoder-only commit.
First sweep the current code and ledger because many older deferral descriptions
predate the configured Chat/Responses/Messages/Gemini migrations. For public
consumers also registered in Phases 8–11, coordinate the owning entry with the
adoption that replaces it. Do not create compatibility branches to postpone that
feature's retirement. Distinct full-width provider JSON/Usage debt remains in
Phase 9; nested effect storage remains in Phase 14. Neither is claimed by a core
message round trip. A real unmet prerequisite keeps the phase open.

## Later phases: capability-sized chunks

Activate these after Phase 6's prerequisites. Each semicolon separates an
independently usable feature chunk, not individual tests or types. The detailed
phase checklist supplies all remaining assertions and original corpus cells.

| Phase | Feature chunks and outcome |
| --- | --- |
| **7 — Stream/transcript API** | **complete (2026-12-04, 7A–7E):** writer-only `Part`, `Streaming.delivered`, `parse_partial_arguments`, the failed partial and the websocket conformance cells; the origin-carrying relay and fold-owned bus writer; the legacy slot writer's retirement; the agent stream item vocabulary with its JSON door and non-exhaustive guards; and the run envelope with the malformed-call dispatch policy |
| **8 — OpenAI family** (8A–8M surface/merge/carrier/corpus/storage/stream/Responses-API/body-check/option-mapping/auth work complete 2026-12-05; checklist closed; the provider dialects' mappings and the agent adoption remain) | Complete public Chat/Responses request, options, media and history API migration with custom consumers; complete stored/realtime/WebSocket routes and their end-to-end conformance, including remaining family-specific deferred work |
| **9 — Gemini family** | GenerateContent public native/options/request retirement complete in 6B.4; Interactions native request/response/stream/history/public typed retirement complete in 6B.5; finish full-width provider JSON/Usage handling and the exact numeric corpus, reusable family media/ID policy and remaining GenerateContent contracts |
| **10 — Anthropic, Cohere, Ollama** | Anthropic public Messages/options/cache complete in 6B.3; Cohere's native Chat/public API and routes complete in 6B.1; Ollama native Chat/public API and routes complete in 6B.2; reconcile its independent embedding/listing obligations — each with both modes, history, tool/media/error cases and obsolete-path retirement |
| **11 — Other providers/catalog** | Complete the shared OpenAI-compatible options and catalog read-through with its dialect matrix; finish each remaining independent provider route/public API and recorded acceptance corpus as a whole feature |
| **12 — Tools/media/errors** | Typed tool execution, context/output, retry and MCP error propagation end to end; media builders/provider responses and shared encode/JSON error behavior across actual consumers |
| **13 — Retrieval** | Named vector-search results, request validation and filter behavior through real stores; embedding/building/distance/tool and loader pipelines with upstream fixtures |
| **14 — Runtime services** | Observation/telemetry equivalence through real unary/streamed operations; serving and effect record/replay through the one-step fold, including full-width nested memory history |
| **15 — Companion scope** | 15A records every companion crate's disposition (internal namespace / shard / conditional / excluded) with its boundary, stand-in and spec; 15B the `rig-cassette` contract, 15C the `rig-agent`/`rig-memory` reachable runtime (its first slice — the deterministic model chooser — landed), 15D the provider SDKs on a named consumer, 15E the vector-store shard template and the exclusions. Record: [companion-scope-phase15.md](next/companion-scope-phase15.md); reasoning: [companion_crate_porting.md](../companion_crate_porting.md) |
| **16 — Release readiness** | Reconcile complete source/test/corpus evidence and adversarial parity; prepare and execute the documented release only after every applicable feature and release gate passes |

For any family already migrated by 6B, these phases finish its remaining options,
public/storage/routes and corpus obligations; they do not repeat the same port.
A feature closes only when its declared scope, all affected ledger rows, original
assertions, consumer migration, retirement and required gates are complete.
