# v0.44.0 Phase 0 — Delta triage and regression corpus

**Upstream baseline:** `654567eb64274fca00cab86cdd32c86b9913769e` (v0.43.0)
→ `2d1071e0e0c602f994e9d6cfd8cf5faea6f53650` (v0.44.0, tagged 2026-10-07).

## Method and disposition

The exact `rig-core` file delta is **369 paths** (119 added, 221 modified, 27
deleted, 2 renamed) across **69 commits** since v0.43.0: `+66,335 / −57,485`
lines. It was obtained with

```bash
git -C vendor/rig diff --name-status v0.43.0..v0.44.0 -- crates/rig-core
```

and the checked-in, exhaustive result is
[`plans/inventory/v44_delta_triage.tsv`](./inventory/v44_delta_triage.tsv).
Changed paths are stripped of their `crates/rig-core/` prefix, as in the v0.43
triage.

v0.44.0 is **another architecture release**, dominated by five new subsystems
that upstream specifies together in `crates/rig-core/TYPED_OPTIONS.md`
(2,472 lines) and lands as a **stack of six phases** — `P1` make room, `P2`
`GenerationOptions`, `P3` model catalog, `P4` typed provider options/extras,
`P5` one raw shape, `P6` citations and cost — plus a rewiring of every provider
wire onto them, an item-shaped assistant history with provenance, streamed
tool-call argument deltas, and a read-through of the OpenAI-compatible
providers through OpenAI's chat types.

Because the stack is strictly cumulative, **this plan's phases 1–6 follow
upstream's `P1…P6` order**. Everything from Phase 7 on is a consumer: a
provider phase that lands before its dependency would have to be re-ported.

As in v0.43, each changed path is assigned to exactly one later phase **by path
heuristic**, not by hand. The `assigned_phase` column is a planning starting
point that the phase must confirm against the actual upstream source and tests
before implementing, and it never marks an unported behavior as ported. A phase's
path count is not its effort: Phase 2 owns four paths and two of them are the
whole `GenerationOptions`/`OptionMap`/`FinalBody` mechanism, while Phase 8 owns
68 paths that are mostly provider test files.

| Assigned phase | Changed paths | What it is | Source-file-sized queue |
| --- | ---: | --- | --- |
| 0 — triage/corpus | 20 | release bookkeeping, test harness | `TYPED_OPTIONS.md`, `Cargo.toml`, `lib.rs`, `test_utils/{completion,streaming,streaming_conformance,mod}.rs`, `tests/{pull_protocol,openai_responses_websocket,websocket_*,serde_policy_allowlist}`, three deleted `tests/*.rs` |
| 1 — make room | 7 | `Usage.cost`, constructors, `#[non_exhaustive]` | `completion/{request,cache_cost,mod}*` |
| 2 — typed generation options | 4 | `GenerationOptions`, `OptionMap`, `request_params`/`FinalBody` | `completion/options*` |
| 3 — catalog + connect-by-reference | 18 | catalog tables, `ProviderRef`, client constructors | `catalog/`, `client/`, `operation/verify*`, `providers/registry*`, `tests/{provider_config_base_url_env,model_listing_warnings}.rs` |
| 4 — provider options + extras | 54 | `ProviderOptions`, `ProviderExtension`, `ReplyExtras` | `completion/provider_options*`, all 20 `providers/*/extension.rs` and `providers/{anthropic,gemini,openai}/options*` |
| 5 — one raw shape + driver fold | 19 | `Reassemble`/`Serves`, one decode/fold step | `wire.rs`, `wire/document.rs`, `driver*`, `operation*`, `test_utils/raw_parity*`, `tests/{driver_adoption,out_of_tree_decoder}.rs` |
| 6 — history, provenance, citations | 15 | `history::adapt`, `Native`/`Origin`, `Citation`/`Source` | `completion/history*`, `completion/message{,/native,/citation}*`, `wire/citation.rs`, `structured_output.rs`, `transcript*`, `test_utils/history*` |
| 7 — streamed argument deltas | 5 | `StreamEvent`/`Transcript` surface | `streaming/*`, `tests/streaming_conformance_websocket.rs` |
| 8 — OpenAI family | 68 | openai, chatgpt, copilot, internal compat, llamacpp | `providers/{openai,chatgpt,copilot,internal,llamacpp}` |
| 9 — Gemini | 34 | gemini wires, grounding, interactions | `providers/gemini` |
| 10 — Anthropic, Cohere, Ollama | 39 | native routes and documents | `providers/{anthropic,cohere,ollama}` |
| 11 — remaining providers | 29 | OpenAI-compatible read-through and the rest | `providers/{openrouter,deepseek,mistral,venice,together,xai,groq,perplexity,minimax,moonshot,xiaomimimo,zai,azure,voyageai,huggingface,doubleword,hyperbolic,mira}` |
| 12 — tools, media, errors, JSON | 25 | typed tool failures, `ToolName`, media constructors | `tool/*`, `error*`, `json_utils*`, `{audio,image}_generation/*`, `transcription*` |
| 13 — vector/embeddings/loaders | 16 | named search results, tightened request | `vector_store/*`, `embeddings/*`, `loaders/*`, `model/listing` |
| 14 — observe/telemetry/serve/effect | 16 | `gen_ai.request.stream`, handler/writer | `observe/*`, `telemetry/*`, `serve/*`, `effect/*` |

The table is derived directly from the 369 rows, not estimated from directory
size.

## Reading the release: what the changelog says vs what the tree holds

The release notes list more changes than the tree carries, because work landed
and was then superseded **inside the same release**. Two examples that matter:

- `transcript::answer_unanswered` (#2699) is in `CHANGELOG.md` but **not in the
  v0.44.0 tree** — the item-shaped-history refactor (#2713) replaced it before
  release. It is not a work item; `completion/history.rs` is.
- `tests/model_programs.rs`, `tests/responses_observation_projection.rs` and
  `tests/websocket_handshake_rejection.rs` were **deleted**; their behavior must
  be found before their Crystal specs are retired (Phase 0's deletion triage),
  because a deleted upstream test is not automatically a deleted behavior.

The rule for this plan: **the tree wins over the changelog**, and a changelog
item absent from the tree is recorded here rather than queued.

## Per-declaration drift: what the path triage cannot see

A path can hold dozens of declarations, so the path table above says *where* the
work is but not *what a phase owes*. The per-declaration twin was produced with
the cross-language-parity skill's `vendor_drift.py` (tree-sitter extraction of
`v0.43.0` against the working tree, then a join against the curated ledger):

```bash
python3 "$SKILL/scripts/vendor_drift.py" \
  --vendor vendor/rig --old v0.43.0 --new v0.44.0 \
  --scan-subdirs crates/rig-core/src crates/rig-core/tests \
  --ledger plans/inventory/rust_port_inventory.tsv \
  --triage plans/inventory/v44_delta_triage.tsv \
  --out plans/inventory/v44_delta_symbols.tsv
```

The result is [`plans/inventory/v44_delta_symbols.tsv`](./inventory/v44_delta_symbols.tsv)
— 6,097 rows, columns
`source_id kind change visibility phase ledger_status upstream_path`, read-only
with respect to the vendor and the ledger. Change kinds are `added` (2,907),
`removed` (2,280), `moved` (470, same name and kind in a new file) and
`moved-away` (440, the old location of a move). Of the added ids, **2,555 are
non-test declarations: 931 `pub`, 1,428 private, 191 `pub(crate)`** — and the
`pub` half is what the port actually owes:

| Phase | New `pub` declarations (non-test) |
| --- | ---: |
| 4 — provider options/extras | **424** |
| 6 — history/provenance/citations | 87 |
| 2 — generation options | 46 |
| 1 / 5 — make room / one raw shape | 36 each |
| 3 — catalog + connect-by-reference | 33 |
| 9 / 10 / 14 / 8 | 21 / 19 / 18 / 14 |
| 0 / 12 / 13 / 7 / 11 | 6 / 6 / 5 / 1 / 1 |

Phase 4's 424 is the mechanical bulk of the release (one `Options`/`Extras` body
per provider); the path count said "54 files", the declaration count says what is
inside them.

### The finding that drove the re-base: 1,155 stale `ported` claims

**1,155 ledger rows still said `ported` (or `partial`) for a declaration that
v0.44.0 removed or moved away** before the re-base — 1,012 test ids, 105
`const`s, 38 methods. This is the rot the ledger's current-state rule exists to
catch, and it is the reason a re-base cannot be a merge of surviving ids:

- **`src/providers/together/completion.rs`: 91 stale `ported` rows, all model
  constants.** Upstream gutted the file from 99 declarations to 8 constants and
  moved Together onto the OpenAI-compatible wire (#2656, "drop mirror types kept
  in step by hand-written conversions"). Every one of the port's
  `Together*`/`TOGETHER_*` mirror types and model constants now has **no upstream
  counterpart** — Phase 11 retires them (or records a divergence), and Phase 3's
  catalog guard would fail a public model constant with no catalog entry.
- **Deleted or renamed provider test files account for most of the test ids**:
  `anthropic/completion/tests.rs` 79, `openai/responses_api/tests.rs` 71,
  `openai/responses_api/streaming/tests.rs` 64, `openai/completion/tests.rs` 61,
  `gemini/completion/tests.rs` 49, `openrouter/completion/tests.rs` 42,
  `anthropic/streaming/tests.rs` 40, `ollama/tests.rs` 36,
  `gemini/interactions_api/tests.rs` 29, `driver/tests.rs` 24,
  `completion/request/tests.rs` 22. A `moved` id keeps its cell; a `removed` one
  is closed against the file that carries the behavior now (Phase 0's deletion
  triage) or recorded as deleted — a test file going away is not a behavior
  change until it is shown to be one.
- **The rest are single methods upstream deleted with their mirror types**:
  `AdditionalParams.new`, `Issuer.new`, `WireIds.new`, `StreamedUserContent.tool_result`,
  `ToolChoice.function`, `ToolDefinition.with_strict`, Gemini's
  `BlockReason#as_wire_str`/`FinishReason#as_wire_str`, Venice's
  `web_search_citations`, and `ImageEmbeddingResponse.new`.

**Rule applied by the re-base (2026-11-23):** a row whose drift change is
`removed`, `gone` or `moved-away` left the ledger, with its record kept in
`v44_delta_symbols.tsv` (declaration + the status it had) and its phase's work
item carrying the behavior it stood for. A `moved` row kept its decision and
recorded `Moved upstream in v0.44: was <old id>`. No row is left `ported` against
an id the pinned tree no longer has, which is exactly what `make inventory`
refuses. **Still open from this list:** the provider test ids removed with their
files (the four listed above), which Phase 0's deletion triage must close against
the file that carries each behavior now — a deletion is not a behavior change
until it is shown to be one.

Two rename **sources** (`src/client/verify/tests.rs`,
`src/providers/internal/device_auth.rs`) show as `unassigned` in the drift report
because the path triage lists rename destinations only (as `git diff
--name-status` reports them). They inherit their destination's phase — 3 and 8
respectively — and the table above is authoritative for them.

A second gate from the skill, `check_kind_vocabulary.py`, gates the curated kind
sets. It was run over the new tree and is green — "6,991 declarations in 6
kinds, no drops: every emitted declaration kind is curated" — so the extraction
did not silently lose a declaration category (the port's ledger uses the
historical `func`/`struct`/`enum`/`trait` labels beside the native vocabulary, and
a Rust scan that stopped emitting one of them would otherwise look like a smaller
release rather than a broken extraction). Re-run it after the manifests are
regenerated.

## Deletion triage: the twenty deleted test files

A deleted upstream test is not a deleted behavior until it is shown to be one.
Every one of the twenty was deleted by **one of two refactors**, not by a
behavior change, so no port cell is retired on the strength of a deletion:

- **#2713** (`a023bd5b4`, "item-shaped assistant history with provenance") — eight
  provider completion suites. The assertions about a turn's shape became the
  per-provider `history_tests.rs` the same commit **added**, plus the shared
  `completion/history.rs` matrix; the wire-shape assertions moved into the wire's
  own request/response tests.
- **#2720** (`daff77b93`, "shape-matched cassettes, encoder snapshots, and a
  coverage gate") — twelve suites. This commit replaced hand-written per-provider
  fixtures with shape-matched cassettes and a mutation-coverage gate, i.e. the
  fixtures moved **out of `rig-core`** into `rig-cassette`'s corpus and the
  `test_utils/` conformance harness.

| Deleted file (v0.43.0) | Deleted by | Where the assertions live at v0.44.0 | Phase 0 disposition |
| --- | --- | --- | --- |
| `src/providers/cohere/completion/tests.rs` | #2713 | `providers/cohere/history_tests.rs` (new), `cohere/chat/tests.rs` (new route) | keep the port's cells; Phase 10 re-points them with the native route |
| `src/providers/cohere/tests.rs` | #2713 | `cohere/embeddings/tests.rs` (survives), `cohere/history_tests.rs` | keep; Phase 10 |
| `src/providers/llamacpp/completion/tests.rs` | #2713 | `providers/llamacpp/extension/tests.rs` (new), the compat wire's own suite | keep; Phase 8 |
| `src/providers/mistral/completion/tests.rs` | #2713 | `providers/mistral/extension/tests.rs` (new), OpenAI chat read-through | keep; Phase 11 |
| `src/providers/ollama/tests.rs` | #2713 | `ollama/chat/tests.rs`, `ollama/history_tests.rs` (both new) | keep; Phase 10 |
| `src/providers/openai/completion/image_tool_result_gate_tests.rs` | #2713 | `openai/wire/chat/document/tests.rs` (the gate is a document rule now) | keep; Phase 8 |
| `src/providers/openrouter/completion/tests.rs` | #2713 | `providers/openrouter/extension/tests.rs` (new), OpenAI chat read-through | keep; Phase 11 |
| `src/providers/venice/completion/tests.rs` | #2713 | `providers/venice/extension/tests.rs` (new) | keep; Phase 11 |
| `src/embeddings/tool/tests.rs` | #2720 | `completion/request/plain_value_tests.rs` + shape-matched cassettes | keep; Phase 13 |
| `src/operation/modality/tests.rs` | #2720 | modality builder cells in `operation/modality.rs`, cassette corpus | keep; Phase 5 |
| `src/providers/gemini/interactions_api/interaction_usage_tests.rs` | #2720 | `interactions_api/history_tests.rs` (new), `client/gemini_caching.rs` usage cells | keep; Phase 9 |
| `src/providers/openai/responses_api/stateless_replay_tests.rs` | #2720 | `completion/history.rs`'s replay matrix (`ReplayTarget`) | keep; Phase 6 |
| `src/providers/voyageai/tests.rs` | #2720 | `providers/voyageai/wire/tests.rs` (survives) | keep; Phase 11 |
| `src/tool/contextual/tests.rs` | #2720 | the tool suites that survive beside it; cassette corpus | keep; Phase 12 |
| `src/tool/portable/tests.rs` | #2720 | `completion/request/plain_value_tests.rs`; cassette corpus | keep; Phase 12 |
| `src/tool/result/migrated_tests.rs` | #2720 | `tool/result.rs`'s typed failures (which land in v0.44) | keep; Phase 12 |
| `src/transcription/provider_response_tests.rs` | #2720 | `provider_response/tests.rs` (modified, shared) | keep; Phase 12 |
| `tests/model_programs.rs` | #2720 | cassette-driven program matrix in `rig-cassette` (not shipped) | keep; Phase 15 decision |
| `tests/responses_observation_projection.rs` | #2720 | `observe/adapter` projection cells + cassettes | keep; Phase 14 |
| `tests/websocket_handshake_rejection.rs` | #2720 | `tests/streaming_conformance_websocket.rs` (survives, modified) | re-read the Crystal cell against the new body |

**What Phase 0 concludes:** none of the twenty is evidence that a behavior left
`rig-core`; each is a fixture or suite move, and the port's cells stay until the
phase named in the last column re-derives them (or records a divergence where the
successor is a companion crate the port does not ship, as with #2720's cassettes
and `rig-cassette`'s coverage gate). The `crystal_refs` consequence is the same
one the re-base applied: a row whose evidence file survives keeps its row; a row
whose upstream id is gone leaves the ledger with its record in
`v44_delta_symbols.tsv`.

## Deletions and moves that break existing Crystal references

| Upstream path (v0.43.0) | v0.44.0 state | Why it matters |
| --- | --- | --- |
| `src/client/verify.rs` | deleted → `src/operation/verify.rs` (+`tests.rs`, renamed from `client/verify/tests.rs`) | the port's `Client` verify door and every ledger row pointing at `client/verify.rs` re-point |
| `src/providers/cohere/completion.rs` (+`tests.rs`) | deleted → `src/providers/cohere/chat.rs` (+`tests.rs`, `wire/document.rs`, `streaming/document.rs`) | Cohere's native documents/citations/`tool_plan` is a **new wire**, not a rename (#2729) |
| `src/providers/cohere/tests.rs` | deleted → `chat/tests.rs` + `history_tests.rs` | the family suite splits by route |
| `src/providers/internal/thoughts.rs` | deleted | the shared thought split moves into the compat wire |
| `src/providers/{chatgpt,copilot}/auth/wasm.rs` | deleted | the wasm auth fork is not portable; record it as a divergence in Phase 8 |
| `src/providers/internal/device_auth.rs` | renamed → `src/providers/internal/auth/device.rs` | device-code auth records re-point |
| `src/client/verify/tests.rs` | renamed → `src/operation/verify/tests.rs` | ledger test ids re-point |
| `src/operation/cached_content.rs` | deleted | Gemini caching verbs move onto the `cachedContents` wire (already the port's shape) |
| `crates/rig-cassette/fixtures/cassettes/openai/truncated_turn_matrix/*` | deleted | upstream reshaped its cassette corpus (#2720): 85 `openai/` cassette directories became 66. The 16 recordings now live in `spec/cassettes/` and win over the vendor corpus, so a pin cannot delete the port's regression cells |
| 17 test files under `src/` (`tests.rs`, `*_tests.rs`) | deleted | each deletion is triaged in Phase 0, not silently dropped |

## Bodies of work the plan must not under-count

- **Options mapping is per wire, and every wire is a spec.** `map_options` has
  no default upstream (`E0046`); in Crystal the equivalent is an `abstract def`
  on the wire's base plus a conformance spec that walks every registered wire.
  The upstream guard suite (`options-mapping`, `options-precedence`,
  `extras-off-decode-path`) becomes three Crystal source-guard specs.
- **The catalog is data.** `src/catalog/models.json` is 1,550 hand-formatted
  lines over 28 providers; the port carries it verbatim and adds the guard test
  that every public model constant has an entry.
- **History replay is a matrix.** `completion/history.rs` is 1,636 lines and
  every provider gains a `history_tests.rs`; `test_utils/history_conformance.rs`
  is the shared matrix.
- **The driver fold is shared.** #2681 ("decode and fold every reply through one
  step, one EOF rule and one fold") is the reason `operation/completion.rs`
  (+2,382 lines changed) and `driver.rs` change together.

## Corpus work carried by Phase 0

- `tests/serde_policy_allowlist.txt` is **new**: the port's serde policy must
  state which shapes may be relaxed, and the spec that reads it must exist.
- The v0.43 corpus files that survive (`pull_protocol.rs`,
  `openai_responses_websocket.rs`, `websocket_off_runtime.rs`) are **modified**,
  so their Crystal cells must be re-read against the new bodies, not assumed
  still-green.
- The v0.43 plan's async-cell discovery (`scripts/parity_inventory_lib.rb`
  reads `#[path::test]` + `async fn`) stays; the v0.44 test manifest is
  regenerated for the new layout.

## Gate state: re-based

Immediately after the pin, `make inventory` failed with 1,747 unledgered ids —
the same state the v0.43 pin commit (`a042aaa`) left behind, and not a regression
to hide by widening a ratchet. The re-base has since landed, on 2026-11-23:

| | v0.43.0 ledger | v0.44.0 ledger |
| --- | ---: | ---: |
| rows | 4,082 | **4,066** |
| `ported` | 3,880 | 2,151 |
| `intentional_divergence` | 202 | 177 |
| `missing` | 0 | **1,738** |
| `partial` / `in_progress` | 0 / 0 | 0 / 0 |

The arithmetic, so a later session can check it: 2,319 rows carried untouched +
9 moved = 2,328 decisions preserved; 4,082 − 2,328 = **1,754 v0.43 ids left the
ledger** because the pinned tree no longer has them (recorded, with the status
each had, in `v44_delta_symbols.tsv`); 4,066 − 2,328 = **1,738 ids new to
v0.44.0**, each registered `missing` with the phase that owns its file:

| Phase | 4 | 8 | 10 | 6 | 9 | 5 | 2 | 3 | 1 | 14 | 12 | 11 | 13 | 7 | 0 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| new ids | 804 | 200 | 180 | 135 | 88 | 78 | 60 | 55 | 51 | 24 | 20 | 19 | 10 | 9 | 5 |

**Why 1,738 and not "the real gap".** Most of these are *discovery renames*, not
new behavior: v0.44 turned free functions into inherent methods (`func::get` →
`method::AdditionalParams.get`), split modules (`openai/completion/*` →
`openai/wire/chat/*`) and reorganized the provider suites onto shared fixtures
(#2677, #2669), and the ledger's ids are path-and-kind keyed. Their first task in
each phase is therefore to **re-point** the row at the cell that already carries
the behavior; only what remains after that is a real gap.

The marker ceiling in `spec/crig/ledger_triage_spec.cr` moved 0 → 1,738 in the
same commit (1,730 after Phase 1's cost slice; `plans/parity.md` carries the
current counts), as that spec requires ("a re-base that surfaces new untriaged
symbols has to say so here"), so the drain is visible and can only fall. The
three ledger specs are green, and `make inventory` reports "Port inventory check
passed (4,066 items tracked)". The generated manifests were regenerated with the
`regex` parser (the vocabulary the curated ledger is keyed on): **2,688 API items
and 1,378 tests**, all three checks green. Migrating the repo's copied parity
scripts (523 lines) to the skill's canonical library (872 lines, `# kinds=` scope
header) is a reviewed change of its own, not part of a re-base.
