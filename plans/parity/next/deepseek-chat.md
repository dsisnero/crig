# Completed feature recipe: DeepSeek Chat replay-target adoption

**Status: complete (2026-11-29, Phase 6 slice 12).** This recipe is retained
for evidence; its instructions describe the pre-adoption work. The finalizer
needed an in-place replacement after the red-first tests exposed its older
contract. See Phase 6 of [v44.md](../../v44.md) for landed evidence and
[the live roadmap](../../parity.md) for current counts. Next:
[OpenRouter Chat](openrouter-chat.md).

## Start here

Read only Phase 6's current item/deferrals in [v44.md](../../v44.md), then run
the four gates with `CRYSTAL_CACHE_DIR=/private/tmp/crig-gate-cache`. The measured
baseline and unrelated files to preserve are in the live roadmap. Never run
concurrent compiles against that cache. No credentials or live provider calls
are needed; HTTP specs need localhost sockets.

Before editing, run the scoped semantic sweep required by `AGENTS.md`, grep the
endpoint/type names, and read every ledger reference for the rows being touched.
Mistral's sweep found the shared encoder and body finalizer already in use.
Reuse those implementations; do not build a second DeepSeek encoder.

## Source and existing seams

All upstream paths below are relative to `vendor/rig/crates/rig-core/src/` at
v0.44.0 (`2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`).

| Read | Purpose |
| --- | --- |
| `providers/openai/wire/chat.rs` (`ReplayTarget`, `finalize`, `messages`, `assistant`) | Native replay and DeepSeek's text-only media/body policy |
| `providers/openai/wire/dialects.rs::DEEPSEEK` | Configured identity, quirks and reasoning field |
| `providers/openai/wire/chat/tests.rs`, `history_tests.rs` | Nearest upstream behavior; full decoder/history cells remain separate debt |
| `src/crig/providers/openai/wire/chat/chat_wire.cr` | `ADOPTED_DIALECTS`, `body_rewrite_only?`, `prepare`, `finalize_body` |
| `src/crig/providers/openai/wire/chat/deepseek_body.cr` | Existing DeepSeek finalizer |
| `src/crig/providers/openai/wire/chat/replay_target.cr`, `history_encoder.cr`, `image_policy.cr` | Shared policy, native encoder and image rules |
| `src/crig/providers/openai/wire/chat/quirks.cr`, `src/crig/providers/openai/wire/dialects.cr` | DeepSeek already owns `reasoning_content`; typed preparation is a no-op |
| `src/crig/providers/openai/config.cr`, `src/crig/providers/openai/wire/route/open_ai_wire.cr` | Real configured and routed driver entrypoints |

Crystal paths are repo-relative. Open only the ledger references relevant to
the adopter; missing rows can lag behavior already implemented in these files.

## Red-first characterization

Add a small per-feature spec beside
`spec/crig/providers/openai/wire/chat_mistral_replay_spec.cr`.

1. The actual configured DeepSeek wire and routed descriptor expose the shared
   replay target. Check API, provider and effective requested model.
2. Same-model native reasoning survives with DeepSeek's field; foreign and stale
   blocks rebuild canonically, failed turns are omitted, and empty assistant
   reasoning fields follow the pinned dialect policy.
3. Foreign tool-call ids and matching results use the same identity mapping.
   Keep OpenAI-only truncation and shared composite-id hashing distinct.
4. Image/video/document downgrades follow DeepSeek's text-only policy; verify the
   existing `DeepSeekBody` rewrite still runs on the native path.
5. Capture and assert the encoded request in both unary and streamed drivers,
   including model override and native replay; response provenance alone does
   not establish that the request used the new encoder.

Keep `chat_deepseek_rewrite_spec.cr`, `chat_reasoning_field_spec.cr`, all Chat
replay/media specs, DeepSeek provider specs and shared history/native/preparation
suites green. Do not sign off the original 14 Chat history tests or native
decoder/writer guards using synthetic stored-native characterization alone.

## Complete, then continue

Run format, lint, full specs, inventory and the no-codegen build. Update the
relevant inventory evidence, all three live plans and any owning-phase deferrals;
commit one atomic `port:` feature. Counts change only when justified by evidence.

After DeepSeek: OpenRouter, Perplexity and Hyperbolic (body-only rewrites), one
feature each. Groq, Mira, llama.cpp, Moonshot and Hugging Face first need their
nontrivial typed rewrites carried onto the native path. Then Responses, native
decoder/writer integration, citations and adoption guards. Keep Phases 7–14 waiting.
