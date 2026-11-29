# Completed feature recipe: OpenRouter Chat replay-target adoption

**Status: complete (2026-11-29, Phase 6 slice 13).** Retained recipe/evidence;
its instructions describe pre-adoption work. Native message rewrites were
bypassed, the cache marker was reused with Phase 11 retirement registered, and
the linked-PDF gap was fixed through the shared converter. Landed evidence is
in Phase 6 of [v44.md](../../v44.md); current counts/order are in
[the live roadmap](../../parity.md). Next: [Perplexity Chat](perplexity-chat.md).

## Resume and existing seams

Run the four gates with `CRYSTAL_CACHE_DIR=/private/tmp/crig-gate-cache` before
editing. Keep the cache off the repo volume, allow localhost mock servers, and
never compile concurrently against that cache. Preserve `.env.enc.json` and
`shard.lock`. No live provider credentials are needed.

Do the scoped semantic sweep, endpoint/type-name grep and ledger-reference reads
required by `AGENTS.md` before adding behavior. Reuse the shared target and
encoder. DeepSeek's [completed recipe](deepseek-chat.md) is historical evidence;
the live roadmap owns current counts and ordering.

Upstream paths below are relative to `vendor/rig/crates/rig-core/src/` at
v0.44.0 (`2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`). Crystal paths are repo-relative.

| Read | Why |
| --- | --- |
| `providers/openai/wire/chat.rs::{rewrite_body,messages,assistant,ReplayTarget}` | Native parts, reasoning-field lookup, tool ids and finalization |
| `providers/openai/wire/dialects.rs::OPENROUTER` | Configured dialect and gateway policy |
| `providers/openai/wire/chat/{tests,history_tests}.rs` | Nearest upstream assertions; original decoder/history cells remain separate debt |
| `src/crig/providers/openai/wire/chat/chat_wire.cr` | Adopted table, no-op typed preparation and finalization seam |
| `src/crig/providers/openai/wire/chat/openrouter_body.cr` | Existing legacy reasoning/image/cache transformations to reconcile |
| `src/crig/providers/openai/wire/chat/{replay_target,history_encoder,image_policy,quirks}.cr` | Shared native replay, dialect/model reasoning field and media rules |
| `src/crig/providers/openai/config.cr`, `src/crig/providers/openai/wire/route/open_ai_wire.cr` | Configured direct/routed driver entrypoints |
| `src/crig/providers/openrouter/completion.cr` | Existing public typed compatibility surface; register retirement rather than duplicating it |

## Red-first behavior to establish

1. Configured direct and routed descriptors attach the shared target and retain
   the correct API/provider/effective requested model.
2. Current own native reasoning/details replay intact; stale/foreign turns
   rebuild canonically and failed turns are omitted. Test both gateway-native
   reasoning and a model whose catalog names a vendor-specific field.
3. Tool calls/results use identity-keyed ids, including whole foreign ids and
   composite normalization; do not revive positional ids or issuer filters.
4. OpenRouter's model-specific image/media policy and native provider parts
   survive finalization. A no-op typed `prepare` does not prove the legacy body
   rewrite matches pinned `rewrite_body`.
5. Capture exact encoded requests through both unary and streamed routed drivers,
   including a model override and native history. Check request encoding as well
   as response provenance.

Keep `spec/crig/providers/openai/wire/chat_openrouter_rewrite_spec.cr`, the shared
Chat replay/media/field specs, `spec/crig/providers/openrouter/` and shared
history/native/preparation suites green. Read the existing Phase 11 registration
for Chat `prompt_caching`/OpenRouter's caching rewrite before changing cache-knob
behavior: it owns mapping the replacement and retiring the old setter together.
Any remaining compatibility behavior needs its upstream source, stand-in and
specs registered in the owning phase in the same commit.

## Finish and hand off

Run all four gates and the no-codegen build; update inventory evidence and all
three live plans, then commit one atomic `port:` feature. Do not sign off the
original Chat history tests or native decoder/writer guards with synthetic native
history alone. Keep `parity.md` below 200 lines / 16,000 bytes.

After OpenRouter: Perplexity and Hyperbolic, one feature each; then the five
nontrivial typed rewrites (Groq, Mira, llama.cpp, Moonshot, Hugging Face), Responses,
native decoder/writer integration, citations and adoption guards. Phases 7–14 wait.
