# Parity history index

**Status: archived.** These pages preserve the former roadmap verbatim except
for relocated links. Historical next steps and gate counts are snapshots, not
the current queue. Start from [the live roadmap](../../parity.md).

| Read when you need | Snapshot |
| --- | --- |
| Review scope and fresh verification of the Gemini, indexed-writer and native-stream commits through `ebf1d23` | [Local commit review — 2026-12-01](local-commit-review-2026-12-01.md) |
| Roadmap context before the split | [roadmap-context.md](roadmap-context.md) |
| Phase 3, slice 2 — the catalog itself (src/crig/catalog/): → Phase 4, slice 1 — the provider-options vocabulary and its merge: | [v44-session-notes-01.md](v44-session-notes-01.md) |
| Phase 4, slice 2 — Guarantee 3's mechanism: → Phase 4, slice 9 — Xiaomi MiMo's extension, the smallest: | [v44-session-notes-02.md](v44-session-notes-02.md) |
| Phase 4, slice 10 — DeepSeek's extension, the second extras-only one: → Phase 4, slice 20 — Mistral's extension: | [v44-session-notes-03.md](v44-session-notes-03.md) |
| Phase 4, slice 21 — Cohere's extension: → Phase 5, slice 6 (2026-11-24) — Anthropic's Messages document: | [v44-session-notes-04.md](v44-session-notes-04.md) |
| Phase 5, slice 7 (2026-11-24) — Gemini's Interactions document: → Phase 5, slice 15 (2026-11-25) — the triage/WARN guards: | [v44-session-notes-05.md](v44-session-notes-05.md) |
| Phase 5, slice 16 (2026-11-25) — the out-of-tree decoder: → Provider phases (7–14) are blocked until Phases 2–6 land. The upstream | [v44-session-notes-06.md](v44-session-notes-06.md) |
| Phase 4's extensions compose, so the order is not free. Anthropic's → Do not "fix" a red gate by widening a ratchet, bulk-marking rows, or | [v44-session-notes-07.md](v44-session-notes-07.md) |
| v0.43 closure snapshot | [v43-closure.md](v43-closure.md) |
| Gate and queue snapshot before the split | [gates-and-queue.md](gates-and-queue.md) |
| v0.43 phase status snapshot | [v43-phase-status.md](v43-phase-status.md) |
| Phase 6 slice 5 — OpenAI Chat replay adoption (2026-11-28): → Phase 3 — the capability families' conformance suite, and the re-base of the | [landed-features-01.md](landed-features-01.md) |
| Phase 13 — the corpus adoption and the release gate; the port closes (8 → The port — the duplicate sweep (no ledger row; process plus one ratchet | [landed-features-02.md](landed-features-02.md) |
| Phase 9 — the review of the Gemini embedding slice, and its fixes (1 ledger → Phase 12 — the deferred answer (6 ledger rows), the phase's last registered | [landed-features-03.md](landed-features-03.md) |
| Phase 12 — the observation publication (no ledger row moved; a behavior → Phase 12 — the handler runtime with the reply observer (17 ledger rows: 16 | [landed-features-04.md](landed-features-04.md) |
| Phase 12 — Reply, the serve layer's second value (7 ledger rows: six → Phase 12 — the observation log (43 ledger rows, the largest single slice of | [landed-features-05.md](landed-features-05.md) |
| Phase 12 — the two descriptors' tagged serde (3 ledger rows), which → Phase 12 — two answer payloads (2 more bus rows): RetrievedDocuments | [landed-features-06.md](landed-features-06.md) |
| Phase 12 — the delivery vocabulary (3 more bus rows): EffectId — the → Phase 13 — ollama/tests (8 rows), and one cell was weaker than | [landed-features-07.md](landed-features-07.md) |
| Phase 13 — the VoyageAI family (11 rows), and one gap in it: → Phase 13 — embeddings and vector_store (22 rows), the first group of the | [landed-features-08.md](landed-features-08.md) |
| Phase 13 — telemetry and id (17 rows), and two gaps the span cells → Phase 13 — the VoyageAI family, verified whole. All 17 rows map: both wires | [landed-features-09.md](landed-features-09.md) |
| Phase 13 — the shared wire model, verified whole. All 45 rows of wire.rs and → Phase 13 — OpenAI's chat-completions family, and the three gaps it hid. | [landed-features-10.md](landed-features-10.md) |
| Phase 13 — Gemini's model-listing wires, and the family's triage closed. → Phase 13 — the completion response's plain-value accessors. CompletionResponse | [landed-features-11.md](landed-features-11.md) |
| Phase 13 — the ledger's WireIds and adapter-pairs triage, and the four gaps → Phase 11 — Hugging Face, the last openai_vendor! media provider, runs | [landed-features-12.md](landed-features-12.md) |
| Phase 11 — xAI, Hyperbolic and Venice run their media on the shared wires. → 4c71f7e Phase 6 — the Anthropic Messages wire's observation projector. | [landed-features-13.md](landed-features-13.md) |
| 68bf430 Phase 6 — the OpenAI Chat wire's observation projector. → 4ee7d5f Phase 9 — Anthropic's Messages wire, with its buffered reply folded. | [landed-features-14.md](landed-features-14.md) |
| 26baa7e Phase 9 — Anthropic's Messages-format dialect vocabulary and → 0dc6a68 Phase 4 — credential and diagnostic redaction (#2546). A resolved token no | [landed-features-15.md](landed-features-15.md) |
| fc0674c Phase 4 — the error/tests.rs taxonomy ledger is closed. Every cell of that → 8295e5b Phase 4 — the credential check reaches the client surface: OpenAI::Client | [landed-features-16.md](landed-features-16.md) |
| Workflow and baseline snapshot before the split | [workflow-and-baseline.md](workflow-and-baseline.md) |
