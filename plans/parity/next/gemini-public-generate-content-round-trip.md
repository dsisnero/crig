# Gemini public GenerateContent round trips (6B.4)

**Status: complete — 2026-12-03.** Next:
[Gemini native Interactions round trips (6B.5)](gemini-interactions-round-trip.md).
Pin: rig-core v0.44.0 (`2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`).

## Capability and actual consumers

The preflight sweep confirmed that public unary and streamed calls already used
the configured native GenerateContent driver. This feature completes portable
options, real public HTTP/agent/storage/recovery assertions and affected legacy
retirement on that existing wire rather than adding another implementation.
Public adapters expose native cache/thought-replay settings and the existing
cache-book driver. REST unary/SSE requests, signed stored thoughts/text/calls,
matching tool results, actual streamed agent tool execution, failed/truncated
canonical partials and explicit continuation are verified through real consumers.

The shared route policy implements pinned REST/Vertex/gRPC option answers, with
catalog reasoning and revision/preview/family fallbacks, budget/effort/off rules,
cache retention refusals, tiers, parallel calls, stop limits and Int32 seed bounds.
Raw/typed/schema precedence and explicit null config behavior have exact originals;
the full Gemini catalog agrees with option validation across more than 300 cells.
Typed include-thoughts/budget and top-K/temperature merge through actual native
requests. The real option-matrix row now names mapped fields and refusals.

## Retirement and organization

Deleted the completion monolith, duplicate GenerateContentRequest/config/schema/
tool conversion, core Content/Part converters, public body/build/with_model
helpers, old signature sidecars and unused typed completion error helpers.
Live response/extension data types now have focused files. Images/transcriptions
build pinned raw JSON requests, preserving raw config fields, explicit nulls and
request temperature precedence. Cache-resource tools/config accept raw JSON;
all existing cache conflict clauses and syntax cells now run through native
encoding, including proof that invalid requests never reach the transport.
Actual examples use raw native JSON rather than deleted config types; the
thinking-budget example uses Gemini 2.5 Flash, which supports that budget.

Only the separate Interactions consumer still needs its positional function-call
helper, now named `InteractionParts` in `interactions_api/interaction_parts.cr`.
Its raw envelope constant and issuer policy retain explicit 6B.5 ownership.
Strict typed media reply DTOs still serve the independent image/transcription
readers and are registered for Phase 9 retirement with their source/spec refs.
No retired completion converter is retained for compatibility.

## Evidence and gates

`spec/crig/providers/gemini/{native_public,extension_native,tool_result_replay,
text_signature,cached_content_request}_spec.cr`, the actual examples and native
wire originals exercise production paths. Existing configured native history,
media/signature policy, citations, observations and failure assertions stay green.
Long-stream metadata is recorded once rather than once per chunk. Gemini 2 omits
local function-response IDs; Gemini 3 uses deterministic aliases. Unsupported
result-image formats are refused by preparation, while native URL images and
ordered inline parts retain their exact payloads.

All 108 pinned Gemini recording files are inventoried; all 80 applicable
GenerateContent recording files pass through actual native framing/decoding and
stored-history checks. Fifteen exact gaps close: 3,531 ported /
167 intentional divergences / 368 missing; triage ceiling 363.
All four gates and no-codegen build pass: 781 lint files, 5,680 examples,
4,066 inventory rows. Logs: `temp/verification/gemini-generate-content-gates-2026-12-03.log`
and `gemini-generate-content-build-2026-12-03.log` in that directory. Cache is
off-volume; no gate process is running.

Semantic pre-sweep found the existing public/native driver. The final scoped
call-graph request did not return; a direct source/caller audit confirmed native
option/body/decoder reachability and removed obsolete helpers. A full test run
hit temporary disk exhaustion (zero assertion failures, four filesystem errors);
disposable compiler/probe caches were cleared and the full gates rerun.

## Remaining ownership

Interactions is the next whole API-family feature. Core native storage and the
global provider-reader signoff remain 6C. Full-width provider JSON/Usage and
independent strict media reply retirement stay Phase 9. There is no local Vertex
or Gemini gRPC implementation: their actual SDK consumers remain Phase 15. The
shared route-policy tests alone make no companion-implementation parity claim.
