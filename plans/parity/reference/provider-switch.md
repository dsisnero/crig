# Provider-switch procedure (v0.43 reference)

**Status: maintained reference.** Read only when this topic is relevant.
Current work and gate counts live in [the roadmap](../../parity.md).

### Provider-switch procedure (reference)

All twelve provider switches landed this way (Groq, Perplexity, Hyperbolic,
Doubleword, Azure, Moonshot, MiniMax, Z.AI, Xiaomi MiMo, Together, Copilot's
Chat half, and Hugging Face). The provider-model half of Phase 7 is complete,
so this is a reference for the next vendor that lands on the wire rather than
a work item.

1. Read `vendor/rig/crates/rig-core/src/providers/<name>.rs` and its dialect
   in `providers/openai/wire/dialects.rs`; note the dialect name (the wire's
   `provider:`), the base URL(s), the auth, and every non-baseline quirk.
   `openai_vendor!(<DIALECT>, …)` means "one model on the Chat wire".
2. Write `spec/crig/providers/<name>_wire_model_spec.cr` **before** touching
   `src/`: a `FakeOpenAIChatServer` bound to `127.0.0.1:0` (it records
   `requests` and, since the Xiaomi switch, `headers`), with the client
   pointed at the dialect's real base shape (bare host for Together/Copilot,
   `<host>/v1` elsewhere; `http://127.0.0.1:1` for a cell that must send
   nothing). Cells: shared body + the dialect's own rule (steering, refusal,
   no `response_format`, …), no `stream` key unary, provider name and
   `raw_response`, issuer-scoped reasoning replay, streamed terminal record +
   message id, plus any client-surface gap the dialect names
   (`base_url_env`, auth header).
3. Run it: expect red where the legacy path genuinely differs. Cells that
   already pass are still worth keeping — they are the characterization that
   must survive the swap. If a cell's *expectation* is wrong, check
   `vendor/rig` before "fixing" the code (a mixed `additional_params.tools`
   array, for instance, replaces the typed tools in upstream too).
4. Switch `completion`/`stream` onto `ChatWire` + `Driver::Model` +
   `HttpTransport`, with the span via `Completion::WireResponseMetadata` and
   the stream via `WireChoices`; delete the typed request class, its
   `ToolChoice` twin, the SSE parser/`StreamingProfile` and any client method
   that only they used (keep whatever the embedding/modality paths still
   call).
5. Retarget the provider's remaining spec cells: either encode through
   `ChatWire` directly (`spec/crig/providers/<name>_main_spec.cr` pattern) or
   move them into the new wire spec; delete cells whose rule now lives on the
   wire and is characterized in
   `spec/crig/providers/openai/wire/chat_*_spec.cr`. Never leave a cell that
   pins an old message upstream no longer uses.
6. Gates, in order: `crystal tool format --check src spec`,
   `ameba src spec`, `crystal spec` (all green; `ameba` ~10 min, `spec`
   ~6–8 min). Then update `plans/parity.md` (Last landed entry, Next up,
   plan-file row, Phase 7 row, the gate-baseline example count, this
   procedure if it changed), `plans/v43.md` (`[x]` bullet + **Next here**),
   `plans/parity/v43-active.md` (`[x]` line + remaining list), and
   `plans/inventory/rust_port_inventory.tsv` (dialect const → "chat half
   complete", plus `CompletionModel.completion`/`.stream`/`type` rows).
7. One atomic `port: <Provider> on the v0.43 wire (#2538)` commit naming the
   divergences (auth header, earlier refusal, dropped message) with the gate
   results and the upstream revision. Stage explicit paths — never
   `shard.lock`.
