# Completed feature recipe: Mira Chat replay-target adoption

**Status: complete (2026-11-29, Phase 6 slice 17).** Retained recipe/evidence.
Native replay, early raw exclusion and content-only finalization landed. Mira's
separate parser/client stack was removed; new/from_env return the shared OpenAI
client on the Mira dialect. Callers/tests migrated directly to the vendor API.
No compatibility branch remains. Follow [the live roadmap](../../parity.md) for
counts. Next: [llama.cpp Chat](llamacpp-chat.md).

## Resume and source

Run all four gates first, with `CRYSTAL_CACHE_DIR=/private/tmp/crig-gate-cache`
off the repo volume. Never compile concurrently against that cache. HTTP specs
need localhost sockets, not credentials. Preserve `.env.enc.json` and `shard.lock`.
Sweep shared/provider behavior semantically, grep names/endpoints and read ledger
refs before writing code. Reuse the target and encoder; follow relevant links
only. The [completed Groq recipe](groq-chat.md) is historical evidence.

Upstream paths below are relative to `vendor/rig/crates/rig-core/src/`, pinned to
v0.44.0 (`2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`). Crystal paths are repo-relative.

| Read | Why |
| --- | --- |
| `providers/openai/wire/dialects.rs::MIRA` | Tools/schema/stream usage disabled, bare-string replies, route and rewrite policy |
| `providers/openai/wire/chat.rs::{encode,base,rewrite_body,ReplayTarget}` | `RawAt::Ignored` discards additional params at assembly; Mira finalization only joins text from content arrays, leaving every other field alone |
| `completion/options/merge.rs::{request_params,BaseInput}` | Check when raw tools are extracted and whether ignored params can influence choice/schema/history before assuming the old typed preparation is equivalent |
| `providers/openai/wire/chat/{tests,history_tests,request_tests}.rs` | Nearest exact assertions; native decoder/history cells stay separate debt |
| `src/crig/providers/openai/wire/chat/chat_wire.cr` | Adopted table, native readiness guard, Mira typed `prepare` and legacy sanitizer |
| `src/crig/providers/openai/wire/chat/{history_encoder,replay_target,image_policy,quirks,body_rewrite,passthrough_tools}.cr` | Shared native policy, text-only image rule and tool merge; avoid another encoder |
| `src/crig/providers/openai/plain_text.cr` | Legacy sanitization removes more than the pinned native content rewrite |
| `src/crig/providers/openai/config.cr`, `src/crig/providers/openai/wire/route/open_ai_wire.cr` | Configured direct/routed driver paths |
| `src/crig/providers/mira.cr`, `src/crig/providers/mira/` | Existing public typed/extension surfaces and bare-string reply path; register retirement instead of duplication |

## Write red cases from the pin

1. Both configured descriptors expose the shared target with exact API/provider,
   route/auth and effective requested model. Capture actual unary and streamed
   routed-driver requests, including model overrides and native history.
2. Preserve own native fields/opaque parts as the pin specifies; stale/foreign
   turns rebuild canonically and failed turns disappear. Mira flattens content
   arrays by collecting string `text` fields and joining with newlines; verify
   mixed/empty arrays and keep unrelated native fields, roles and empty turns.
3. Ignore additional params according to pinned merge timing, including raw
   messages/tools/stream options and typed field overrides. Do not infer this
   from the sanitizer's old late deletion; inspect `BaseInput`/history behavior.
   Unsupported typed tools use shared history projection and are not advertised.
4. Model/media rules follow the shared text-only target. Keep bare JSON-string
   unary/stream behavior and reply provenance green; no decoder/history sign-off
   from synthetic native inputs alone.

Keep `spec/crig/providers/openai/wire/chat_plain_text_rewrite_spec.cr`, shared
replay/media/field and history/native/preparation suites, all `mira*` provider specs and example/error/native HTTP cases green. The pin
has no Mira extension module. User direction supersedes the original recipe:
remove old interfaces and migrate callers directly to the vendor API.

## Finish

Run all four gates and the no-codegen build. Update inventory evidence and all
three live plans, commit one atomic `port:` feature, and check the roadmap stays
below 200 lines / 16,000 bytes. Original native writer/history tests and source
adoption guards remain separate until their actual assertions pass.

After Mira: llama.cpp, Moonshot and Hugging Face, one reconciled adopter each;
then Responses, native decoder/writer integration, citations and guards.
Phases 7–14 still wait.
