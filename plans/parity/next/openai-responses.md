# Next feature: OpenAI Responses target and native input adoption

**Status: completed in Phase 6 slice 21 (2026-11-29).** Historical bounded
handoff; its reset snapshot below describes the pre-feature state. Resume with
[the xAI Responses handoff](xai-responses.md) and the live roadmap.
Read [the live roadmap](../../parity.md) and only Phase 6's current item/deferrals
in [v44.md](../../v44.md). Updated 2026-11-29.

## Reset snapshot — no prior chat needed

- **Last feature:** `a0f0042` — Hugging Face native Chat/vendor API, Phase 6
  slice 20. The named Chat adopter queue is complete; Phase 6 is still open.
- **Next feature:** OpenAI's Responses target and native input, starting only
  with the OpenAI dialect. Other Responses contracts come in later bounded slices.
- **Last verified baseline:** format, lint, specs, inventory and no-codegen
  build all green; 653 lint files / 5,003 examples / 4,066 inventory rows.
  Log: `/private/tmp/crig-huggingface-final.log`. Re-run gates after resetting;
  the log/cache may be gone and are not prerequisites for resuming.
- **Inventory:** 3,176 ported / 170 intentional divergences / 720 missing;
  untriaged ceiling 662. A `ported` API row does not prove its native decoder tests.
- **Working tree:** no unfinished feature changes. Only unrelated pre-existing
  `.env.enc.json` and `shard.lock` changes remain; never stage or discard them.
- **Read order:** `plans/parity.md`, this handoff, then only the current
  **Pick up next** / relevant deferrals in `plans/v44.md`. Use the ledger for
  the specific symbols being changed. Do not reload completed feature archives.

After the baseline, sweep Responses replay/input/context behavior, open the
hits and their ledger refs, then write the first red case: configured direct
and routed OpenAI Responses descriptors must expose a Responses implementation
of the shared `History::ReplayTarget` contract.
A focused proposed spec is
`spec/crig/providers/openai/wire/responses_native_replay_spec.cr` (not present
yet); reuse existing coverage if the sweep finds it. Follow that with exact
captured native input on both driver paths so the feature does not stop at a
detached policy object.

**Known work that must not be accidentally signed off:** the original 14 Chat
history tests and native writer/decoder/source guards remain owed in Phases 6–8.
Moonshot unsigned Anthropic thinking remains missing in Phase 10. The old typed
Chat request/issuer/positional-id APIs and model-name tool guard remain Phase 8
retirement work; native Chat already bypasses that guard. These are registered
in `plans/v44.md`, not reasons to preserve compatibility interfaces.

## Resume

Run the baseline with the cache off the external volume:

```bash
make format
CRYSTAL_CACHE_DIR=/private/tmp/crig-gate-cache make lint test
make inventory
```

Never compile concurrently against that cache. Mock HTTP specs
need localhost sockets, not credentials. Preserve unrelated `.env.enc.json` and
`shard.lock`. Do the scoped semantic sweep, name/endpoint grep and ledger-ref
reads before planning types: Responses already has typed replay/serialization
under several names. Replace/reuse it or register its retirement; no second
implementation without an explicit migration of the standing behavior.

**User direction:** match the pinned vendor API directly, remove old interfaces
and migrate callers/tests. No compatibility shims. Read only relevant links;
completed Chat recipes are historical evidence, not the current queue.

## Pin and concrete files

Upstream paths below are relative to vendor/rig/crates/rig-core/src, pinned to
v0.44.0 (2d1071e0e0c602f994e9d6cfd8cf5faea6f53650). Crystal paths are repo-relative.

| Read | Why |
| --- | --- |
| `providers/openai/responses_api/wire.rs::Responses` and `impl ReplayTarget` | API/provider/model, wire-owned tools, /call_id, item identity, reasoning needs_next, model/media policy and stored/context-bound continuation |
| `providers/openai/responses_api/mod.rs` and its supporting modules | Native input/base construction, tool/custom/hosted items and replay ordering; verify actual module paths with rg |
| `providers/openai/responses_api/{history_tests,wire/tests}.rs` | Exact input/replay assertions and response-only stripping; source/decoder cells require actual native decoding |
| `completion/{history,message}.rs` and native/writer source the cells reference | Shared identity/dependency and native fingerprint contract; do not recreate it |
| `src/crig/providers/openai/responses_api/wire.cr` | Existing descriptor has api(openai.responses) but no replay target; encode uses responses_request/typed to_json_value |
| `src/crig/providers/openai/responses_api.cr` | Existing request/input items, issuer/positional replay and serialization; sweep before implementing native history |
| `src/crig/providers/openai/{config,completions_client}.cr`, `wire/route/open_ai_wire.cr` | Configured direct Responses and routed completion doors, shared native client, effective model and route |
| `src/crig/completion/{history,native}/`, `operation/completion.cr` | One adapter, context and preparation path already implemented in Phase 6 |
| `spec/crig/providers/openai/{responses_phase_replay,responses_replay}_spec.cr`, `wire/{responses_wire,responses_wire_decode}_spec.cr` | Existing semantics to verify/migrate; do not assume their ledger status proves native adoption |

## Bound the first slice, then write red cases

Start with OpenAI's configured Responses route and its shared target/native input
path. Review the current Responses contracts before deciding what can land in one
atomic feature; other dialects (xAI/OpenRouter/Copilot/Azure/Codex) and indexed
native decoder/writer integration may need separate bounded adopters. Register
any postponed behavior with source/standing-file/spec refs in its owning phase.

1. Direct config.responses and routed completion on an explicit Responses route
   expose the target with exact api/provider/effective requested model. Capture
   actual unary and streamed routed-driver requests, not only detached descriptors.
2. Port identity for message/id/phase, reasoning/id/encrypted_content and call
   type/id; /call_id pairing and reasoning needs_next must agree with the shared
   adapter. Own native items replay, stale/foreign items rebuild, failed turns
   disappear and dependency order stays exact.
3. Implement stored/context-bound continuation policy from the pin, including
   wire-owned tools in declares_tools. Check context fields and per-request model
   overrides before inferring any policy from the old issuer-only serializer.
4. Match the pin's image/file and o1-mini/o1-preview tool policy, canonical and
   native input shapes, raw precedence and response-only-field removal. Reuse
   existing request/base construction where possible; retire duplicate paths.

Keep all shared history/native/preparation, origin/stop and agent-fold suites,
Responses wire/field/media/tool/replay tests and native client/routed reassembler
cases green. Do not weaken old assertions to keep an obsolete API; migrate them
to the vendor contract. Existing source adoption guards, original Chat history
cells and native decoder/writer items remain owed until their real assertions pass.

## Finish

Run all four gates plus the no-codegen build, update inventory and all three live
plans, and commit one atomic feature. Keep parity.md under 200 lines / 16,000 bytes.
Hand off the next exact Responses/native writer feature with its files instead
of a broad unbounded queue. Phases 7–14 still wait.
