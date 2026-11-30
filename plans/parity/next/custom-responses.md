# Next feature: generic/custom Responses native adoption and fallback retirement

**Status: complete — Phase 6 slice 27, 2026-11-30.**
Thirteen custom-contract cases prove the shared native path; the private typed
fallback and provider allowlist are deleted. Next: [native decoder/writer](responses-decoder.md).
Original scope follows for reference.
Read `plans/parity.md` first; preserve unrelated `.env.enc.json` / `shard.lock`.
Run four baseline gates with cache `/private/tmp/crig-gate-cache`; HTTP specs need
loopback sockets. No live keys or OAuth are needed.

Pinned rig-core v0.44.0 (`2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`):
`providers/openai/responses_api/{wire.rs,mod.rs}` implements one target for every
configured Responses wire. All named port adopters now share native input, but
`src/crig/providers/openai/responses_api/wire.cr::replay_target` still has a
provider allowlist and `typed_responses_request` still handles custom dialects.
Its `apply_contract` drops raw Codex fields unlike the pin.

Sweep with chiasmus scoped to `src/crig/providers/openai/**/*.cr`, then open the
hits, grep endpoint/type names and read ledger refs. Characterize a custom
OpenAI, Codex and xAI contract, on direct and explicitly routed doors, before
replacing the private typed fallback. Cover effective provider/model, native
identity/dependencies, capabilities/media, strict tools, system placement,
stored continuation, raw precedence, forced mode/store/ciphertext and real
unary/streamed requests. Respect custom configuration and envelope callbacks.

Remove the allowlist and private typed request/apply-contract helpers when all
real consumers use the shared target/body. Check `request_builder.cr`, public
`ResponsesRequestBuilder` and WebSocket readers before deleting shared helpers:
their API migration is registered in Phase 8 of `plans/v44.md`, not permission to
break callers. Keep the six named Responses replay suites, shared wire/route/
storage specs and public ChatGPT/Copilot/Azure/xAI cases green. Indexed native
decoder/writer, response-only stripping, citations, nine original Responses
history cells, 14 Chat cells and adoption guards remain separate follow-ups.

Finish four gates, no-codegen build, inventory and three live plan updates;
commit one atomic `port:` feature. Do not sign off decoder/history guards using
synthetic native attachments. Semantic graph reachability is conservative under
dynamic driver dispatch; actual captured requests are necessary evidence.
