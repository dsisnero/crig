# Feature record: stream/transcript contract (Phase 7)

**Status: 7A landed (2026-12-04); 7B (bus writer + slot retirement), 7C (agent stream
items) and 7D (runtime envelopes) remain.** Pin: rig-core v0.44.0
(`2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`).

## Resume

Read `../../parity.md` **Where we are** / **Pick up here**, then the Phase 7 checklist in
`../../v44.md`. Run all four gates with `CRYSTAL_CACHE_DIR` off the repo volume. Never stage
the unrelated `.env.enc.json` or `shard.lock` changes.

## 7A — the public stream/transcript contract (complete)

- `Crig::Streaming::Part` has no public constructor: `initialize` is private (Crystal makes
  `new` private with it) and the crate's own door is `Part.of(index)`, used by the writer and by
  a serialized part's read-back. Upstream keeps `Part::new` `pub(crate)`; the door is the
  recorded divergence. All spec writers now build parts through `Part.of`.
- `Crig::Streaming.delivered(items)` is the content a serialized item sequence delivered — every
  part that ended, plus the text of a part still open — canonical, because no provider end
  arrived (upstream `streaming::delivered`). The websocket conformance cells read a cut reply
  through it.
- `JSONUtils.parse_partial_arguments` (with `Crig::Streaming.parse_partial_arguments` as the
  vocabulary's door) ports the pin's display-only argument reader: the raw-control/stray-
  backslash repair, the incomplete-`\u` cut and the bounded object-prefix read, with the
  upstream table (cut text, escapes, numbers, repair, every prefix, non-object tops). Its ledger
  row is registered in Phase 12 but it landed here because the stream vocabulary documents it.
- The failed partial turn is characterized twice: over the port's scripted wire (which states no
  finish vocabulary, as the upstream mock) the partial's stop is `StopReason::Error` carrying the
  failure, and over the Responses wire any cut reply is a failed turn whose text before the
  failure stays.
- The four `streaming/event/tests.rs` cells were already covered by
  `spec/crig/streaming/event_spec.cr` (part round trip, unchecked item read-back, misshapen item,
  image part with its event names); their rows now carry that evidence.
- **Websocket streaming conformance**:
  `spec/crig/providers/openai/responses_api/websocket_conformance_spec.cr` runs the family's five
  manifest scenarios over the production session loop (a scripted peer) and the same frames
  through the Responses wire: `partial_tool_args` (a reply cut mid-arguments synthesizes no
  terminal and surfaces no call), `zero_usage_terminal` (a usage-less terminal completes with no
  counter reported), `malformed_frame` (one corrupt frame ends the turn as a `ProviderError` of
  kind `Json`, the session cannot be read again, and the text before it stays), `unknown_event_frame`
  (skipped by the session without error; the wire emits exactly one unknown item and the choice is
  unchanged) and `refusal` (refusal text is delivered as text without an error).
- **Session fix:** a websocket message that is not JSON now ends the turn as the unified
  `ProviderError.json` failure and marks the session failed (upstream's `fail_session` + `From`
  conversion), instead of leaking `JSON::ParseException`.
- Ledger: 7 rows moved to `ported` (`delivered`, the partial-turn cell, the four event cells,
  `parse_partial_arguments`); the ratchet moved 324 → 317. The websocket suite's registry cell
  stays a documented Rust-harness divergence whose scenarios the new spec covers.

## 7B — the origin-taking bus writer (next)

- Pinned `serve/writer.rs` and `operation/completion.rs` require the writer's origin and
  finish/failure policy to be fold-owned. `src/crig/serve/writer.cr` still starts
  `Turn.new("")`, writes through the legacy slot API (`open_text`/`write_text`/`end_text`,
  `open_reasoning`, `write_call`) and learns its provider only in `finish(provider, end)`.
- Move it onto the indexed writer (`open`/`push`/`finish` with `Block`), supply the origin at
  fold construction, keep `Finish#error`/stop, and then delete the legacy slot writer from
  `src/crig/operation/turn.cr` with its `Wire::Out` doors (`open_text`, `write_text`, `end_text`,
  `open_reasoning`, `write_reasoning`, `end_reasoning`, `reasoning_block`, `open_call`,
  `push_arguments`, `close_call`, `abandon_call`, `tool_call`, `image`, the pending-call doors).
- Keep `spec/crig/serve/{writer,inline,reply,recorder,layer,dropped_serving,erased_handler,observe}_spec.cr`,
  `spec/crig/operation/{completion,pending_calls,fragment_reconciliation}_spec.cr` and the
  folded-response specs green. This is the last consumer of the slot API; the provider decoders
  already use the indexed protocol.

## 7C — agent stream item contracts

- `Crig::MultiTurnStreamItem` (`src/crig/agent/prompt_request/streaming.cr`) has no JSON door in
  either direction; upstream is `#[serde(tag = "type", rename_all = "camelCase")]` over newtype
  variants. Decide the encoding here, add per-item round-trip cells, and keep
  `spec/crig/agent/streaming_spec.cr` and `spec/crig/streaming/event_spec.cr` green.
- The four `rig-agent` `#[non_exhaustive]` types (#2735): `MultiTurnStreamItem`,
  `InvalidToolCallAction`, `PromptError`, `StreamedTurnEvent`. Each guard is its exhaustive
  `case` plus a member-walk cell; `spec/crig/completion/non_exhaustive_guard_spec.cr` covers the
  rig-core types today.

## 7D — persisted runtime envelopes and malformed dispatch

- Complete the persisted runtime state/schema and raw-token dispatch for
  `src/crig/agent/run.cr::from_json` (full UInt64 nested message offsets, retry/accounting
  state), with full-width runtime-envelope cases. Keep
  `spec/crig/agent/{native_stream_history,run_serialization}_spec.cr` and
  `spec/crig/completion/stored_history_offsets_spec.cr` green.
- Finish the pinned malformed-dispatch hook policy (`run/mod.rs::malformed_tool_call_context`,
  the engine's pending-tool dispatch): known-name calls with `invalid_arguments` reach the
  invalid-call policy and consecutive-malformed retry controls, with actual native HTTP cases.
  The current stand-in is the early invalid-arguments branch in
  `src/crig/agent/runner.cr::execute_single_call`.

## Evidence

- Gates at the 7A commit: `make format`, `make lint` (793 files), `make test` (5,443 examples),
  `make inventory` (4,066 rows), plus `crystal build src/crig.cr --no-codegen`.
- 7A specs: `spec/crig/streaming/{delivered,event,transcript_round_trip}_spec.cr`,
  `spec/crig/json_utils/partial_arguments_spec.cr`,
  `spec/crig/providers/openai/responses_api/websocket_conformance_spec.cr`.
