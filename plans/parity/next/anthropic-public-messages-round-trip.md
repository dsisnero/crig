# Anthropic public Messages round trip (6B.3)

**Status: complete — 2026-12-02.** Next feature:
[Gemini public GenerateContent round trips (6B.4)](gemini-public-generate-content-round-trip.md).
Pin: rig-core v0.44.0 (`2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`).

## Capability and retirement

The public `CompletionModel` delegates unary and streamed calls to the existing
prepared Messages wire and shared driver. Actual saved native history and tool
results replay through public HTTP in both modes; the agent executes one tool
and replays signed reasoning. Truncated/failed replies retain canonical partials,
skip failed history by default and support explicit continuation. MiniMax, Z.AI
and Xiaomi wrappers preserve their serving dialect rather than claiming Anthropic.

Portable generation options now have pinned per-model/per-dialect answers,
including catalog thinking, raw/typed output configuration precedence, cache TTLs
and four-breakpoint budgets, parallel tool choice, sampling/tiers/stops and exact
refusals. Static-prefix and manual caching use the same native encoder. Strict
tool schemas resolve local root references and flatten root conjunctions while
preserving optional properties and supported nested unions/bounds. The two
original extension deferred halves assert typed container replacement and merged
format/effort/task budget through actual prepared encoding.

Deleted `anthropic/completion.cr`, `streaming.cr` and `model_listing.cr` retire
old typed body/content/response/cache/issuer/slot and duplicate HTTP readers.
Focused `models.cr`, `cache_ttl.cr`, `cache_creation.cr`, schema files and the
public driver adapter own the surviving API. Public model listing and verification
use the configured wires and supplied transport. A supplied Crystal HTTP client
serves real requests and streams before EOF; its adapter serializes use of that
client. Dialect defaults normalize endpoint suffixes before appending paths,
fixing Xiaomi's doubled `/v1`. Retired model IDs and implicit unknown-model token
fallbacks are removed; actual callers use catalog models or an explicit cap.

## Evidence

`spec/crig/providers/anthropic/{native_public,public_stream,wrapper_public,
bound_http_client,extension_native}_spec.cr` covers actual consumers. Native
wire specs retain the completed configured history/media/citation/cache/error and
observation assertions. New exact original option/cache/adversarial/request/event/
dialect cells supplement those; existing typed assertions migrate to pinned
native behavior and core storage, including canonical foreign thinking, joined
system text, content arrays and appended opening signature fragments.

All 187 pinned Anthropic recording files are inventoried. All 185 applicable
Messages recording files run through the native driver, with raw framing and
saved history asserted; empty stop-sequence replies preserve an empty choice
without fabricating an assistant message. No network credentials are needed.
Thirty-nine exact missing ledger rows close. Inventory: 3,516 ported /
167 intentional divergences / 383 missing; triage ceiling 378.

All four gates and no-codegen build pass: 739 lint files, 5,593 examples,
4,066 inventory rows. Logs: `temp/verification/anthropic-gates-2026-12-02.log`
and `anthropic-build-2026-12-02.log` in that directory. Cache is off-volume;
no gate process is running.
Semantic pre-sweep found the existing native wire, which was adopted rather than
duplicated. Final scoped dead-code graph was reviewed: dynamically dispatched
wire/trait methods remain roots; the separate unused listing parser was retired.

## Remaining ownership

Full-width Anthropic JSON/Usage/cache counters remain explicitly registered in
`../../v44.md` Phase 9 with current Int64 stand-ins and specs. This feature makes
no UInt64-width claim. Interactions, remaining public providers and global core
storage/provider-reader signoff retain their own 6B/6C owners. Phase 10's
independent non-chat reconciliation is not claimed by Messages adoption.
