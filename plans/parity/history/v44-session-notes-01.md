# v0.44 session notes — part 1

**Status: archived snapshot (2026-11-28).** Historical figures and next steps
are preserved as recorded; resume only from [the live roadmap](../../parity.md).

**State, in one sentence.** `vendor/rig` is pinned to `rig-core` **v0.44.0**
(`2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`); the ledger is re-based onto it
(**4,066 rows: 3,172 `ported`, 170 `intentional_divergence`, 724 `missing`**,
every missing row naming the phase that owns it); **Phases 0, 1 and 2 are
landed** (their deferrals are registered in the phases that own them),
**Phases 3–5 are complete** and **Phase 6 is live**: Phase 3's catalog
and connect-by-reference, Phase 4's twenty-three slices — the
provider-options vocabulary (`ProviderOptions`, `ExtensionOptions`,
`OptionsError`) with `Descriptor#api` and the provider layer in the merge, the
`extras-off-decode-path` guard (Guarantee 3), and **all twenty-one provider
extensions** (Groq's, llama.cpp's, OpenAI's, OpenRouter's, Anthropic's,
Gemini's, Xiaomi MiMo's, DeepSeek's, Perplexity's, ChatGPT's, Copilot's, xAI's,
Together AI's, Moonshot's, Azure OpenAI's, MiniMax's, Z.AI's, Mistral's,
Cohere's, Venice's and Ollama's) with the conformance walk. **Phase 5 is complete
with eighteen slices landed** — the reply-extras door (nineteen cells), the
frame-typed reassembler mechanism on both driver paths, Ollama's `/api/chat`
document, OpenAI Responses' document behind the shared classifier, Cohere's
native chat document, Anthropic's Messages document on all five dialects,
Gemini Interactions' document behind the shape-only route, Gemini
GenerateContent's document, OpenAI Chat's document on every dialect, Cohere's
router over the native and Compatibility APIs, and the one `raw` shape with its
parity harness (92 recorded pairs, one cell each, plus the corpus walk) — so
**every document upstream has is rebuilt here and agrees with the unary body it
mirrors**; and **the nine streamed-extras parity cells**, which fold one turn both
ways and compare the typed extras — they caught two bugs the document parity could
not see (the route wire named no reassembler; a streamed reply lost its route).
**The driver's one-step fold** has landed as well (the interim decoder-record
channel is gone; `raw` is the transport's body, else the wire's rebuild, recorded
when the reply ends). **The serde wall landed in slice 14** (`spec/crig/serde_wall_spec.cr`,
`spec/support/serde_wall.cr`, `spec/serde_policy_allowlist.txt`): seven cells and
128 justified parse patterns, including typed reads; malformed and stale entries
fail. **The triage/WARN guards landed in slice 15**
(`spec/crig/driver_adoption_spec.cr`, `spec/support/driver_adoption.cr`): nine
specs using Crystal's syntax parser plus a conservative macro-literal fallback.
**Slice 16 landed the out-of-tree vendor decoder's two original cells**
(`spec/crig/driver/out_of_tree_decoder_spec.cr`, `spec/support/out_of_tree_wire.cr`):
interleaved calls retain their late ids and close order; the vendor document is
exact on unary and streamed paths when the transport reports none. The document
assertion was red before attaching the reassembler. **The runtime/replay source
guards moved to Phase 6**, with their current stand-ins and required specs: they
need integrated `Origin`, `ReplayTarget` and `AssistantContent.replay`. The
Origin value landed in P6 slice 1; its runtime adoption and the replay APIs
remain absent. Both rows remain `missing`; a scan of absent API names would be vacuous.
**Slice 17 landed Ollama's split raw placement**:
`Wire::Chat#encode` now uses `FinalBody.request_params` and the upstream seven
`TOP_LEVEL` keys. Raw `num_ctx` beats typed options under `options`; endpoint
keys stay top-level, raw tools append, and schema waits for tool results. The
request-reuse tests found two shared merge bugs (raw tools removed from the
request and nested provider options overwritten through aliases), both fixed
with owned JSON copies. Four cells drained in slice 17. **Slice 18 reconciled all remaining
Phase-5-assigned rows (original 57 plus one differently-worded Copilot row)** (2026-11-26):
`plans/inventory/v44_phase5_reconciliation.tsv` records each exact upstream ID,
stand-in, required green specs and the unmet assertion. One existing final-value
behavior is proven by `spec/crig/operation/fragment_reconciliation_spec.cr`.
Copilot's recorded-stream extras cell exposed a sparse-usage decode bug; the
pin's default-zero reasoning token field is now honored, and the original
filter assertion passes in `spec/crig/providers/copilot/extension_spec.cr`;
**56 stay missing** (20 now registered in Phase 6, 36 in Phase 7). Phase 5 is
complete by implementation plus explicit registration of these remaining items,
not by claiming the new writer/native/citation APIs exist. At that close,
missing was 827 and the marker ceiling was 769. **Phase 6 slice 1 landed the native value substrate** (2026-11-27):
`src/crig/completion/native/` provides `Api`, `Origin`, `Fingerprint`, `Native`,
`Opaque`; eleven red-first specs cover their JSON laws, exact route identity,
lenient stored metadata and sorted-key/whole-number FNV. Fixed Rust vectors pin
float digits, negative zero, exponent thresholds, subnormals, UInt64 and Unicode.
Thirteen declaration rows ported (missing 827 → 814, ceiling 769 → 756).
**Slice 2 then landed native block/message lifecycle:** all five original
native tests plus stale edits, local-id projection, concrete native slots and
assistant turn helpers; `StopReason`/`turn_failure`; malformed tool arguments
with raw text and readable partial objects. Seventeen new examples, 32 rows
ported (missing 814 → 782, ceiling 756 → 724). Legacy storage/readers and opaque
writer adoption are registered in Phases 6/7, not declared equivalent.
**Slice 3 landed the shared target-aware history adapter:** all 17 original
history tests plus eleven policy/identity/request cases; exact replay/pairing/media
and system policies; identity-keyed `WireIds`; error results. Twenty-eight new
examples, 45 rows drained (missing 782 → 737, ceiling 724 → 679).
**Slice 4 adds actual preparation and fold-owned provenance (2026-11-28):**
replay descriptors, routed/returned prepared requests on both driver paths,
resolved model and upper-layer context, origin/stop/errors in responses and
agent history, preserved copies/JSON and the original unknown-finish cells.
Twenty-one new examples; 12 rows drained (missing 725; ceiling 669).
**Slice 5 adds OpenAI Chat target/encoder adoption (2026-11-28):** direct and
routed descriptors use shared preparation, identity-keyed ids and the native
replay door. Twelve characterization examples; missing 724, ceiling 668.
**Pick up next: Azure Chat target, then remaining provider replay adopters.**
Other built-in wires and the public legacy typed history surface remain on their
registered issuer/positional path. Native decoder/writer integration and exact
provider history cells stay owed in Phases 6–8. All four gates pass (644 lint files, 4,849 examples, 4,066 inventory rows).
The `map_options` halves go with their wires (OpenAI's `options.rs`,
1,585 lines / 34 rows, in Phase 8; Anthropic's in Phase 10; Gemini's in Phase 9).

**What the 2026-11-24 session did** (`git log --oneline` has the detail):

- **Phase 3, slice 2** — the catalog itself (`src/crig/catalog/`):
  `Catalog` (entries sorted by vendor then id, `get`/`find`/`find_vendor`/
  `resolve`/`merge`/`each`, plus `lookup`/`lookup_snapshot`/`reads_images_or`/
  `split_reference`/`vendor_of`/`undated`), `Row` (JSON::Serializable, with its
  `rig` object `Strict` so an unknown fact is an error as upstream's
  `deny_unknown_fields` makes it), `ModelSpec`, `Pricing` + `#cost`,
  `ReasoningSupport`, `CacheSupport`, `Modalities`, `Sampling`, `Compat`,
  `CatalogError`, and `models.json` copied byte for byte from the pin. Four specs:
  `models_json_spec.cr` (the copy is the pin's, 1,422 rows over 26 vendors, sorted
  and unique, the nine `KEYS` renames, one known row's facts),
  `catalog_spec.cr` (the seven lookup cells), `model_spec_spec.cr` (row → spec,
  the unknown-fact error, a catalog-only entry) and `pricing_spec.cr` (the cost
  arithmetic). Ceiling 1,684 → 1,654. Two findings: the checked-in data is
  already in rig's vendor names (so `KEYS` renames nothing in it), and `cohere` +
  `ollama` are skipped — upstream registers both as OpenAI-shaped selections,
  this build keeps them native, and Phase 11 now carries the flip to 28
  vendors / 1,492 rows.
- **Phase 3, slice 3** — the catalog validates and Guarantee 4's walk:
  `ModelSpec#validate` answers upstream's `UnsupportedOption` (nil when the model
  takes what the request sets) and `ReasoningSupport#refusal`/
  `CacheSupport#refusal` state each sentence it can refuse, ported from the two
  upstream cells plus the four reasons those cells do not reach
  (`spec/crig/catalog/validation_spec.cr`). Guarantee 4's walk
  (`spec/crig/catalog/guarantee_four_spec.cr`) reads every `NAME = "value"`
  constant in `src/crig/providers/**`, tells a model id from a URL, a credential
  variable, a version, a header, a JSON key and a mime type by name and value (as
  upstream's guard does), and resolves each in `Catalog.builtin` under its
  provider's vendor: **450 walked, 309 resolved, 141 registered** with exact
  counts and the phase that closes each (Together 90, Ollama 24, Cohere 19,
  Anthropic 3, Mistral 3, DeepSeek 2), so a new constant fails until it is
  catalogued or registered and a registered one that becomes catalogued fails
  until the record shrinks. #2704's two constants (`DEEPSEEK_FLASH`,
  `GEMINI_3_8_FLASH`) are in and priced. Nine ledger rows drained, ceiling
  1,654 → 1,645.
- **Phase 3, slice 4** — connect-by-reference:
  `Providers::Registry::{ConnectError, ModelSelector}` and `Registry.connect`
  (`src/crig/providers/registry/{connect_error,model_selector,connect}.cr`) — a
  selector is a catalog entry or a reference in either grammar, a catalog-only
  provider is refused naming the companion crate that serves it, and the doors
  delegate to `ProviderConfig#completion_model`. Also `ProviderConfig#base_url`/
  `#with_base_url` (#2700). Seven upstream cells ported
  (`spec/crig/providers/registry/{connect,base_url}_spec.cr`): both connect
  cells, both base-URL cells, the vendor-identity pair and the repeated-field
  refusal. Twelve ledger rows drained, ceiling 1,645 → 1,633.
- **Phase 3, the last two items** — #2691 and the listing warning:
  `AnthropicConfig.with_key(dialect, api_key)` replaces
  `with_dialect(api_key, dialect)` so both families build a provider from a
  dialect the same way (every call site follows, plus a cell pinning the order);
  `a_rejected_verification_keeps_its_reply` is ported (a 500/529/429 keeps its
  reply and `Retry-After`, a 401/403 is the credential verdict and still keeps
  the reply, its request id and its non-retryability); and
  `tests/model_listing_warnings.rs` is ported for what it tests — the cursor
  guards' **absence** on a listing the provider ends, the rig#2339 regression,
  added red against a simulated exhaust-time warning (the plan's item said
  something the tree does not). Two ledger rows drained, ceiling 1,633 → 1,631.
  The `VerifyClient` traits are kept as a recorded divergence, and #2691's
  Bedrock/Vertex halves are registered in Phase 15.
- **Phase 3, the catalog-priced cost path** — the phase's last item and Phase 1's
  deferral: `src/crig/operation/priced.cr` (`Operation::Priced`) keeps a
  provider-reported cost and otherwise prices a reply's counters at
  `Catalog::Pricing#cost` for the requested model (falling back to the reported
  model, then a dated snapshot), skipping the providers the catalog does not bill
  (ChatGPT, Copilot, Ollama). The fold attaches it in `Turn#response`, where
  upstream calls `priced`. The catalog installs its price through a hook rather
  than being required by the fold — the catalog's entries carry `ProviderId`s, so
  requiring it from `operation` pulled the provider tree in ahead of the client
  capability modules, and a probe building one file alone failed to load (that
  failure is what the three provider client files' new `require` of
  `client/verify` also fixes). Cells: `completion_cost_spec.cr` ports the four
  upstream cost cells; the `ollama` half is asserted as the Phase 11 gap the
  catalog's shape spec pins. Ceiling 1,631 → 1,627; Phase 5's registration of the
  four cells is corrected there.
- **Phase 4, slice 1** — the provider-options vocabulary and its merge:
  `src/crig/completion/options/{provider_options,extension_options,options_error,
  reply_extras,provider_extension}.cr` — per-provider entries of sections with the
  typed options' refusal check (a closure; equality compares sections and failure
  messages only), `ExtensionOptions` stating `#provider`/`#sections` (data, not a
  serde derive)/`#unsupported`, `OptionsError`, `ReplyExtras` + `reply_field`.
  `Crig::Wire::Descriptor` gained the **`api`** a route section is keyed by, and
  the layer is read in all three merge sites that must agree — `Merge.check` (a
  failed entry, then each refusal named `"<provider>.<section>.<field>"`),
  `FinalBody.request_params` (between the mapped options and
  `additional_params`) and `Merge.param`. `CompletionRequest#provider_options`/
  `#provider_option` carry it, written only when a provider has an entry. Cells:
  `provider_extension_spec.cr` ports ten upstream cells through a fake two-route
  provider. Sixteen ledger rows drained, ceiling 1,627 → 1,611; the two marker
  traits and the extras cells stay `missing` until the first real extension lands.
  **Slice 2** then landed Guarantee 3's mechanism:
  `spec/crig/completion/extras_off_decode_path_spec.cr` walks the provider tree
  and fails on any typed-view name outside an `extension` module (checked red by
  adding a real violation and reverting it).
