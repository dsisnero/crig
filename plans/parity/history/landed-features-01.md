# Landed feature history — part 1

**Status: archived snapshot (2026-11-28).** Historical figures and next steps
are preserved as recorded; resume only from [the live roadmap](../../parity.md).

### Last landed (recent; the full history is `git log --oneline`)

- **Phase 6 slice 5 — OpenAI Chat replay adoption (2026-11-28)**:
  own-dialect target on direct/routed descriptors, shared preparation and native
  replay encoder, identity-keyed ids, media policy and pinned hash vectors.
  Twelve new characterization examples; one row drained (missing 724; ceiling
  668). All four gates pass (644 lint files, 4,849 examples). Next: Azure Chat target, other provider adopters,
  native decoder/writer integration, citations and adoption guards.

- **Phase 6 slice 4 — completion preparation and fold-owned provenance (2026-11-28)**:
  routed replay descriptors and returned prepared requests on both driver paths;
  requested/reported identity, context, stop/error/unknown-finish policy in
  responses and agent history; copy/JSON preservation. Twenty-one new examples,
  12 rows drained (missing 725; ceiling 669). Four gates pass: 642 lint
  files, 4,837 examples, 4,066 inventory rows.
  Next: provider replay/legacy readers, citations and adoption guards.

- **Phase 6 slice 3 — shared target-aware history (2026-11-27)**: adapter,
  target/replay policy, identity-keyed aliases, error results and the public
  target-aware request door. All 17 original history tests plus eleven boundary
  cases; 28 new examples, 45 rows drained (missing 737; ceiling 679).
  Four gates green (639 lint files, 4,816 examples, 4,066 inventory rows).
  Next: actual preparation/fold-owned provenance; legacy issuer/positional ids,
  provider metadata readers, citations and adoption guards remain registered.

- **Phase 6 slice 2 — native block/message lifecycle (2026-11-27)**: native
  slots, v1 projections/current/stale lookup, canonical/opaque laws, flattened
  assistant origin/stop and turn helpers; StopReason/turn_failure and normalized
  malformed ToolFunction arguments. Five original native and five message tests
  signed off; 17 new examples, 32 rows drained (missing 782; ceiling 724).
  Four gates green (621 lint files, 4,788 examples, 4,066 inventory rows).
  Next: target-aware history adaptation; legacy storage/readers and opaque
  writer adoption registered explicitly in Phases 6/7.

- **Phase 6 slice 1 — native provenance values (2026-11-27)**: five value
  types, eleven red-first specs and pinned Rust fingerprint vectors. Thirteen
  declaration rows ported; missing 814, ceiling 756. Four gates green (4,771
  examples). Next: integrate block/message native lifecycle and port the five
  original native tests before history adaptation.

- **Phase 5 slice 18 — ledger reconciliation (2026-11-26)**: all 58 reviewed
  rows audited, 1 existing characterization proven, 1 Copilot sparse-usage fix,
  56 still missing and explicitly
  registered in Phases 6–7. Phase 5 complete. Next: Phase 6 native provenance
  foundations from `completion/message/native.rs` and its tests. Four gates
  green (4,760 examples).

- **Phase 5 slice 17 — Ollama split raw placement (2026-11-25)**:
  actual wire on FinalBody, five native-body/reuse specs plus the original
  precedence cell, two shared-merge ownership fixes. Four rows drained.
  Four gates green (4,758 examples). Next: reconcile the 57 ledger rows still
  assigned to Phase 5 before closure.

- **Phase 5 slice 16 — the out-of-tree decoder (2026-11-25)**: both original
  vendor-decoder cells (late ids and exact unary/streamed documents). The two
  adoption guards remain missing and are registered in Phase 6 with their
  absent provenance prerequisites. Four gates green (4,753 examples).
  Next: Ollama's `raw_beats_typed` split mapping.

- **Phase 5 slice 15 — the triage/WARN guards (2026-11-25)**: nine specs
  guard the single policy driver, distinct classifier/serde scopes and complete
  WARN bodies; unexpanded macros cannot hide a site. Five rows drained.
  Next: the runtime/replay adoption cells, then the out-of-tree document cell.
  Four gates green (4,751 examples).

- **Phase 5 slice 14 — the serde wall (2026-11-25)**: seven source-guard
  specs and 128 justified raw/typed JSON patterns; malformed and stale entries
  fail. Inventory: 3,057 ported / 170 divergences / 839 missing. Next: the
  triage/WARN guards and their scope/capture self-tests, then the adoption and
  out-of-tree cells. Four gates green (4,742 examples).

- **Phase 3's slice order written down** (`a875899`, `docs:`): the catalog needs
  `ProviderId`'s catalog variant before anything compiles against it, so that lands
  alone first; then the catalog with `models.json` copied verbatim, then
  `ModelSpec::validate` with the guarantee-4 walk, then connect-by-reference.
- **§12.1's Anthropic caching deletion** (2026-11-23, `port:`, `8459652`):
  `with_automatic_caching`/`with_automatic_caching_1h`/`automatic_caching?`/
  `automatic_caching_ttl` deleted from the model and the `Messages` wire, with
  their params, stored fields and the typed-versus-raw TTL conflict;
  `with_prompt_caching`, `with_static_prefix_cache_ttl` and `CacheTtl` stay, and a
  raw top-level marker is now the only top-level marker. A retirement spec pins it;
  five Anthropic caching cells moved `ported` → `missing` because upstream drives
  them through `cache(Short/Long)` now (ceiling 1,682 → 1,687, with the record).
- **The `option_matrix` golden** (`85986ba`): nine completion wires × eight
  options, each set alone, against `Merge`/`Push`/`Omit`/`Refuse` cells — all
  `Refuse` until a provider phase maps the option, with a fake row proving the
  comparing cells.
- **The pre-encode option check** (`7e4f6d9`): `Wire::Operation#prepare` +
  `Operation::Completion#prepare` running `Merge.check` in the driver beside
  `validate`, in both modes, so a refused option reaches no encoder.
- **The one completion-body merge** (`af07ca8`): `Options::{FinalBody, BaseInput,
  RawAt}` + `Merge` — `FinalBody.request_params` the only builder (private
  `initialize`), precedence base → mapped options → `additional_params`, each
  refusal under the request's policy, `Merge.param` the sanctioned pre-encode
  reader.
- **The request carries its options** (`d34110a`): `CompletionRequest#options` +
  `#options(value)`, written only when not default, so a request that sets none is
  byte-for-byte the v0.43 document.
- **The `map_options` door** (`59d0db6`): `Options::Mapper`, a completion-only
  marker whose `abstract def` fails an includer that does not answer, included by
  all nine completion wires, with a compile-time walk.
- **The option mapping vocabulary** (`5891676`): `Options::{OptionFields,
  Mapping, OptionMap}` + `GenerationOptions#fields`, guarded by `OptionMap`'s
  eight-argument constructor.
- **The typed generation options** (`13ff916`): `Crig::Completion::Options::*`
  with `ProviderError.unsupported_option`/`EncodeError.unsupported` as the carrier.
- **The streamed vocabulary reads back on its own** (`6fa2b0a`): `StreamEvent`,
  `Part` and `Item(StreamEvent)` decode, and `Transcript.parse_prefix` reads
  through the type instead of the deleted private mirror.
- **The non-exhaustive guard** (`1ce3de4`): each marked enum's doc comment names
  its exhaustive cases and `non_exhaustive_guard_spec.cr` walks every member;
  Crystal forbids an `else` on an exhaustive case, so the compiler is the guard.
- **The typed tool name** (`d23d17e`): `Crig::Completion::ToolName`, refusing an
  empty name at construction and on decode, carried by `ToolDefinition#name`.
- **Phase 1's third slice — media constructors name their encoding**
  (2026-11-23, `port:`): upstream's #2685 landed: `UserContent.audio` becomes
  `audio_base64`, `document` becomes `document_text`, and `document_base64` joins
  them, so a constructor states its encoding (video's trio already did). Every
  call site follows (the OpenAI chat decoder's `input_audio`/`file_data` arms and
  five providers' specs), and `spec/crig/completion/media_constructors_spec.cr`
  pins each source kind plus the absence of the old names. The chat decoder's
  `file_data` arm keeps the `string` source it had — splitting the data URL into
  `document_base64` is registered for Phase 8, because #2685 renamed
  constructors without changing a decode path.
- **Phase 1's second slice — the vector-search surface** (2026-11-23, `port:`):
  upstream's #2683 landed: `additional_params` is gone from
  `VectorSearchRequest`, its builder and its wire form (a v0.43 payload reads
  back without it), and a backend's sample ceiling is a typed
  `VectorStoreError::SamplesOutOfRange` reporting `ErrorKind::Request`,
  non-retryable, instead of a builder string. Two new cells in
  `spec/crig/vector_store/request_surface_spec.cr`; the request's wire and
  builder cells were re-pointed at the new shape and the cell that exercised the
  removed field retired with the API. Ledger: the upstream
  `samples_out_of_range_is_a_non_retryable_request_error` cell is drained, so the
  triage ceiling is **1,730 → 1,687**.
- **Phase 1's first slice — the cost of a turn** (2026-11-23, `port:`):
  `Crig::Completion::Cost` (`src/crig/completion/cost.cr`) is v0.44.0's USD cost
  type — optional input/output/cache_read/cache_write parts, a required `total`,
  parts omitted on the wire, `from_parts`/`from_total`, part setters that leave
  the total alone, and `+` that always sums the total but keeps a part only when
  both sides know it. `Usage` moved out of the `completion.cr` monolith into
  `src/crig/completion/usage.cr` and gained `cost`; its sum now follows v0.44's
  rule (an unreported side is the identity, and a summed cost is unknown when one
  side reports none). `spec/crig/completion/cost_spec.cr` carries the seven
  upstream cells plus the sum rules. Ledger: 8 rows drained and `is_reported`
  re-pointed at `usage.cr`, so the triage ceiling is **1,738 → 1,730**.
- **The v0.44.0 ledger re-base** (2026-11-23, `port:`): the curated ledger moved
  from the v0.43.0 tree to `2d1071e0`. Measured: 4,082 rows → 4,066 — 2,319
  carried untouched, 9 moved (each recording `Moved upstream in v0.44: was <old
  id>`; one carried a kind change, because v0.44 turns free functions into
  inherent methods), **1,754 v0.43 ids are gone from the pinned tree** (their
  record, with the status each had, is `v44_delta_symbols.tsv`), and **1,738 ids
  new to v0.44.0 are registered `missing` with the phase that owns each file**.
  Statuses: 2,151 `ported`, 177 `intentional_divergence`, 1,738 `missing`. The
  marker ceiling in `spec/crig/ledger_triage_spec.cr` moved 0 → 1,738 in the same
  commit, so the drain is a visible ratchet that can only fall. The generated
  manifests were regenerated with the `regex` parser (the vocabulary the ledger is
  keyed on): 2,688 API items and 1,378 tests. `make inventory` reports "4,066
  items tracked" and the three ledger specs are green.
- **The v0.44.0 pin and its plan** (2026-11-23, `chore:`): `vendor/rig` moved from
  v0.43.0 to `v0.44.0` (`2d1071e0`), and the new target opened as
  [`plans/v44.md`](../../v44.md) — 17 phases whose first six follow upstream's own
  `TYPED_OPTIONS` `P1…P6` stack (typed generation options, model catalog with
  connect-by-reference, typed provider options and reply extras, one `raw` shape,
  citations and cost) and whose remaining phases rewire the providers and the
  shared layers onto them. The delta is recorded as
  [`plans/inventory/v44_delta_triage.tsv`](../../inventory/v44_delta_triage.tsv)
  (369 `rig-core` paths: 119 added, 221 modified, 27 deleted, 2 renamed, over 69
  commits) with its method and deletion table in
  [`plans/v44_phase_0_triage.md`](../../v44_phase_0_triage.md). The pin changed only
  `vendor/rig` and `plans/`, and left the ledger keyed to a tree that no longer
  exists under it (`make inventory` failed with 1,747 unledgered ids, the same
  state the v0.43 pin commit left); the re-base landed the same day — see the
  entry above.
- Phase 13 — **the async test reconciliation; the last v0.43.0 item closes**:
  `scripts/parity_inventory_lib.rb` now discovers every test attribute form
  (`#[test]`, `#[tokio::test]`, any `#[path::test]`) and an `async fn`, which
  exposed **361** upstream test ids the ledger had never seen. All 361 are
  reconciled as `ported` with the cell or implementation that carries them
  (the driver, wire, streaming, observe, embeddings, operation, serve, vector
  store and provider groups map to near-verbatim cells). The only cluster with
  no dedicated cells was `tests/openai_responses_websocket.rs`'s session-turn
  semantics, so `websocket_script_spec.cr` gained eight cells — the chain from a
  completed turn, no chain after a failed one, a late `response.done` filtered
  per turn (even after the chain is cleared), send-while-in-flight,
  send-after-close and read-before-send — proved non-vacuous by dropping the
  pending-done record (three fail). Manifests: 4,082 port inventory rows and
  1,615 tracked tests; ledger 3,880 ported / 0 missing / 0 partial / 202
  divergences.
- Phase 3 — **the capability families' conformance suite, and the re-base of the
  two items that named a newer upstream**: `spec/crig/client/capability_family_spec.cr`
  builds each family from one configuration with a non-default base URL and
  asserts the encoded payload's route, the configuration's credential header,
  the declared capabilities and that the model still holds the same wire — eight
  cells, proved non-vacuous by mutation (a wrong route or credential fails six).
  The two checklist items that named `Provider`/`Has*`/`BoxedHttpClient` are
  registered as work for the next upstream target with the evidence that the pin
  has none of them (`vendor/rig` grep), because the plan was written against a
  newer `rig-core` than v0.43.0.
