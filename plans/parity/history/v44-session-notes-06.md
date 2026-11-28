# v0.44 session notes — part 6

**Status: archived snapshot (2026-11-28).** Historical figures and next steps
are preserved as recorded; resume only from [the live roadmap](../../parity.md).

- **Phase 5, slice 16** (2026-11-25) — **the out-of-tree decoder**:
  the two original `tests/out_of_tree_decoder.rs` cells now live in
  `spec/crig/driver/out_of_tree_decoder_spec.cr` with a vendor-owned frame,
  public-writer-only decoder, independent reassembler and transport reporting no
  document (`spec/support/out_of_tree_wire.cr`). Interleaved calls retain late
  ids, names, parsed arguments and close order; the exact vendor document keeps
  raw argument strings on unary and streamed paths. The document assertion was
  red with `Unreassembled`, green after attaching `VendorDocument`; the existing
  generic echo fixture was not duplicated. One row drained. Two adoption guards
  were explicitly triaged into Phase 6, still `missing`: runtime history is
  built by `AgentRun#assistant_msg` / streamed choice assembly without Origin,
  and Responses' history reads `text.additional_params` without a replay door.
  All stand-ins and required specs are registered in Phase 6. Ceiling 834 → 831,
  missing 834 → 833. Four gates green (603 linted files, 4,753 examples,
  4,066 inventory rows); `crystal build --no-codegen src/crig.cr` green.
  **Next: Ollama split mapping**, then Phase 6.

- **Phase 5, slice 17** (2026-11-25) — **Ollama split raw placement**:
  `Wire::Chat#encode` now uses `FinalBody.request_params` / `RawAt.split` with
  the pinned seven endpoint keys, raw tools appended, upper-layer validation
  and output-schema deferral. The original `raw_beats_typed` cell now drives
  the actual wire; five `wire/raw_placement_spec.cr` cells cover the native
  body and reuse. Two real shared-merge ownership bugs were red before their
  fixes: `raw_layer` removed tools from the request, and nested upper merges
  overwrote its typed provider options. Incoming JSON values are now cloned,
  and raw extraction works on a duplicated map. Legacy base/history encoding
  is reused without raw placement; its retirement is registered in Phase 10.
  Four rows drained, missing 833 → 829, ceiling 831 → 827. A phase-close sweep
  found **57 other rows still assigned to Phase 5**, so reconciliation is next;
  the phase stays open instead of treating the old queue's last-item claim as
  proof of completion. Four gates green: format, lint (603 files), test (4,758
  examples), inventory (4,066 rows); no-codegen build green too.

- **Phase 5, slice 18** (2026-11-26) — **ledger reconciliation and phase
  closure**: the dated audit `plans/inventory/v44_phase5_reconciliation.tsv`
  records all 58 reviewed rows' exact upstream IDs, stand-in, required specs
  and unmet assertion. One final-value case already works: a new id without a
  new tool name continues incomplete arguments; its original assertion is now
  in `spec/crig/operation/fragment_reconciliation_spec.cr`. The other **56 remain
  missing** (20 explicitly owned by Phase 6, 36 by Phase 7), with concrete work
  items registered in both phases. Similar names were not equivalents: current
  drafts reserve some positions on first data, do not carry native/citation
  lifecycles, have unnamed tool starts and emit arguments only at close.
  The broader close sweep found Copilot's differently-worded stream-extras
  registration too. Its original recorded test was red on an omitted
  reasoning_tokens field; the pin's serde(default) zero now applies, and the
  filter assertion passes without changing the recording. Missing 829 → 827;
  untriaged markers 827 → 769 (56 reassignments are triage, not completed ports). **Phase 5 is
  complete; Phase 6's native foundations are next.** Four gates green: format,
  lint (603 files), test (4,760 examples), inventory (4,066 rows); no-codegen
  build green too.

**What the 2026-11-23 session did** (`git log --oneline` has the detail):

- re-pinned to v0.44.0 and opened [plans/v44.md](../../v44.md) (17 phases), with the
  369-row path triage and the 6,097-row per-declaration drift;
- re-based the ledger (4,082 → 4,066; 2,319 untouched, 9 moved, 1,754 v0.43 ids
  dropped with their record in `v44_delta_symbols.tsv`, 1,738 registered
  `missing`), regenerated the manifests (2,688 API items, 1,378 tests) and moved
  the triage ratchet 0 → 1,738;
- fixed the corpus the pin deleted: 16 upstream cassettes now live in
  `spec/cassettes/` and `Crig::Cassette` resolves local-copy-first;
- triaged all 20 deleted upstream test suites (fixture moves by #2713/#2720 — no
  behavior lost) and re-pointed the verify door;
- **Phase 1, slice 1** — `Crig::Completion::Cost` + `Usage#cost` with v0.44's sum
  rules (`src/crig/completion/{cost,usage}.cr`);
- **Phase 1, slice 2** — the vector-search surface (#2683): `additional_params`
  gone, `VectorStoreError::SamplesOutOfRange`;
- **Phase 1, slice 3** — media constructors name their encoding (#2685):
  `audio_base64`, `document_text`, new `document_base64`;
- **Phase 1, slice 4** — the typed tool name (#2689):
  `Crig::Completion::ToolName` in `src/crig/completion/tool_name.cr`, refusing an
  empty name at construction *and* on decode, carried by `ToolDefinition#name`;
- **Phase 1, slice 5** — the `#[non_exhaustive]` guard (#2735):
  `spec/crig/completion/non_exhaustive_guard_spec.cr` walks every enum the release
  marks as growing (`FinishReason`, `BodyRewrite`; `StopReason` lands in Phase 6),
  and each type's doc comment names the exhaustive cases that guard it — Crystal
  forbids an `else` on an exhaustive case, so the compiler is the guard;
- **Phase 1, slice 6** — the streamed vocabulary reads back on its own (#2723):
  `StreamEvent`, `Part` and `Item(StreamEvent)` decode from their serialized form,
  and `Transcript.parse_prefix` reads through the type instead of the private
  `parse_item`/`parse_event` mirror, which is deleted;
- **Phase 2, slice 1** — the typed generation options (#2750):
  `Crig::Completion::Options::GenerationOptions` plus its six enums and
  `UnsupportedOption` (`src/crig/completion/options/`), carried by
  `ProviderError.unsupported_option`/`EncodeError.unsupported`; ceiling
  1,729 → 1,704;
- **Phase 2, slice 2** — the option mapping vocabulary: `Options::{OptionFields,
  Mapping, OptionMap}` + `GenerationOptions#fields`; ceiling 1,704 → 1,698;
- **Phase 2, slice 3** — the `map_options` door: `Options::Mapper`, a
  completion-only marker whose `abstract def` fails an includer that does not
  answer, included by all nine completion wires, with a compile-time walk that
  fails the build for a completion wire that skipped it;
- **Phase 2, slice 4** — the request carries the options:
  `CompletionRequest#options` + `#options(value)`, on the wire only when not
  default (so a request that sets none is unchanged); ceiling 1,698 → 1,697;
- **Phase 2, slice 5** — the one merge: `Options::{FinalBody, BaseInput, RawAt}`
  + `Merge` — `FinalBody.request_params` the only builder (a private
  `initialize`), the precedence base → mapped options → `additional_params`, each
  refusal under the request's policy, `Merge.param` the sanctioned pre-encode
  reader; ceiling 1,697 → 1,683;
- **Phase 2, slice 6** — the pre-encode option check:
  `Wire::Operation#prepare` + `Operation::Completion#prepare` running
  `Merge.check` in the driver beside `validate`, so a refused option reaches no
  encoder in either mode; ceiling 1,683 → 1,682;
- **Phase 2, slice 7** — the `option_matrix` golden: nine completion wires ×
  eight options, each set alone, against `Merge`/`Push`/`Omit`/`Refuse` cells —
  all `Refuse` until a provider phase maps the option, with a fake row proving the
  comparing cells;
- **Phase 2, slice 8** — §12.1's Anthropic caching deletion: the
  automatic-caching knobs, their stored fields, their params and the
  typed-versus-raw TTL conflict are gone; `with_prompt_caching`,
  `with_static_prefix_cache_ttl` and `CacheTtl` stay, and a raw top-level marker
  is now the only top-level marker. Five Anthropic caching cells moved `ported` →
  `missing` (upstream drives them through `cache(Short/Long)`), so the ceiling
  **rose** 1,682 → 1,687 with that record in the same commit, and they are
  registered in Phase 10;
- wrote the re-pin procedure down (this file + `AGENTS.md` + `docs/resuming.md`)
  and Phase 3's four-slice order into [plans/v44.md](../../v44.md).

**The next work item, in order:**

1. **Phase 4 is closed and Phase 5 is next** — one raw shape: the reassembler and
   the driver's one-step fold. **Twenty-nine registered rows already wait there**
   (fifteen `ReplyExtras` door cells plus thirteen streamed/`raw` parity cells —
   Ollama's `raw_beats_typed` among them, which needs that phase's
   `RawAt::Split`), and landing it drains them together; every one has its
   portable half ported already. Sizes and shapes were measured on 2026-11-24 (rows in
   `plans/inventory/rust_port_inventory.tsv` under each provider's
   `extension.rs`, lines from the pin); each is **one commit**:

   | # | provider | rows (decls / cells) | `extension.rs` + `tests.rs` | sections it keys | what the port already has |
   | --- | --- | --- | --- | --- | --- |

   Then **§12.3: delete the three provider setters a typed body option replaces**
   (Phase 4's last checklist item, no rows of its own — it retires port surface).

   **The slice recipe, proven over all twenty-one** (Groq's through Ollama's,
   each one commit):
   - **sweep first** — `chiasmus_search` over the provider's tree, then `rg` every
     ledger name. Eleven of Gemini's declarations and 37 of OpenRouter's were
     already ported under another name; a hit means reuse (re-point the row) or
     retire the stand-in, never a second implementation.
   - **an `extension.cr` file** the guard exempts by path, types nested in its
     `module Extension` when a name would collide with the family's own (Gemini,
     and the raw reply views everywhere); `PROVIDER` read from the family's
     `PROVIDER_NAME` or the dialect's `.name` — **never** a `NAME = "value"`
     literal, which Guarantee 4's walk reads as a model id (add `PROVIDER_NAME`
     to the family when it is missing; several were).
   - **one API string per route, spelled where it is read** — in the extras'
     guard and in each wire's `Descriptor#api` — with a cell pinning them
     together. A cell then proves each route reads only its own section.
   - **cells through the harness** (`spec/support/provider_extensions.cr`):
     `extension_body` for what the provider layer writes, `extension_encoded_body`
     for what the wire itself encodes, `extension_recorded_reply` for a recorded
     reply, `extension_assert_no_reserved_leaf` for the reserved-leaf walk.
   - **the judgement rule**: a cell whose assertion is about what a *wire* does (a
     mapped option, a body default, `agent` replacing `model`, `continues_stored`,
     a resume, the response's `ReplyExtras` door, a stream's `raw` parity) stays
     `missing` and is registered in that wire's phase — **Phase 5 for the door and
     the streamed parity, the provider's own wire phase for the rest** — while the
     half that is the provider layer's is ported under its own name and named in
     the plan as the cell that must stay green. Every deferral costs 2–3 rows;
     budget for it rather than weakening an assertion.
   - **one line in `EXTENSION_WALK`** (with the API its extras read) and one in
     the walk's macro list; the ledger rows flip to `ported` with the cell named,
     the marker ceiling in `spec/crig/ledger_triage_spec.cr` falls by exactly the
     rows drained, and `plans/v44.md` + `plans/parity/v44-active.md` + this file's
     **Where we are** block are refreshed in the same commit.
2. **Then Phase 5** (one `raw` shape: the reassembler and the driver's one-step
   fold) — **twenty-five registered rows already wait there**, and landing it
   drains them all at once: fifteen `ReplyExtras` door cells (Anthropic, Azure,
   Copilot ×2, DeepSeek, MiniMax ×2, Moonshot ×2, Perplexity, Together, xAI ×2,
   Xiaomi MiMo ×2 — `reply.extras::<X>()` and the other-provider `None` checks) and
   ten streamed/`raw` parity cells (the nine `extras_read_alike` ones plus
   Copilot's recorded stream). Every one has its portable half ported already, so
   this phase lands the door and flips rows rather than writing new views.
   Then Phase 6 (history replay, provenance, citations). **Nothing in Phases 7–14
   starts before Phase 6 is green** — the `TYPED_OPTIONS` stack is cumulative.
3. **Registered elsewhere, do not start them here:** the agent half of #2723
   (Phase 7), §12.1's Chat/OpenRouter caching knobs (Phase 11), Anthropic's
   `top_level_cache_control` and the two extension cells Phase 4 could not pin —
   the history container and the mapped-effort merge (Phase 10), Gemini's six
   wire-shaped cells (Phase 9), Moonshot's mapped-thinking cell (Phase 11), the
   rest of `ToolName` (Phase 12), Cohere/Ollama registering as OpenAI-shaped
   selections so their catalog tables join (Phase 11), #2691's Bedrock/Vertex
   halves (Phase 15), and the nine streamed-extras parity cells plus the ten
   `ReplyExtras` door cells (Phase 5).

**Before changing code after a reset**, confirm the baseline:

```bash
make format && CRYSTAL_CACHE_DIR=/private/tmp/crig-gate-cache make lint test
make inventory
# 603 files, 0 failures; 4,742 examples, 0 failures; 4,066 items, 0 stale
```

**Four traps to keep in view.**

- **Provider phases (7–14) are blocked until Phases 2–6 land.** The upstream
  `TYPED_OPTIONS` stack is cumulative; a wire ported early is ported twice.
  Phases 1–4 are done, so the stack is at Phase 5 (the one raw shape) — and every wire's `map_options` still answers
  `Refuse` until its own provider phase replaces them, which is what the
  `option_matrix` golden records.
