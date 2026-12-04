# Feature record: stream/transcript contract (Phase 7)

**Status: Phase 7 complete — 7A–7E landed (2026-12-04).** Pin: rig-core v0.44.0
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

## 7B — the origin-taking bus writer (complete)

- `Streaming::Relayed` gains the `Origin` item the pin sends before a reply's first item
  (`Relayed.origin`), and `RelayedStream` applies it to its fold through the new
  `Turn#origin=`, so a reply cut short states where it is from. `Streamed#fold_origin` and
  `into_relay` hand the origin over; `DynModel#relay` uses the erased stream's own origin
  (`ErasedStream#origin`) or the descriptor's.
- `Serve::Reply.written(origin, &block)` sends the origin first (upstream's sender-reserved
  slot) and `StreamWriter` is fold-owned: it is constructed with the origin, writes text and
  reasoning through `Turn#run_item` (`Block.text`/`Block.reasoning`, so a part of another kind
  ends the open run), writes a whole tool call through `Turn#write_content` under a rig-issued
  local id, and `finish(end)` closes the open runs and folds under the writer's origin.
  `Turn#close_open` now closes the indexed runs too (the active run completes, everything else
  is cut short), which is what makes a writer's last part end.
- Compiler note: `RelayedStream` reads through a puller proc instead of holding
  `Iterator(Relayed)`, because this compiler's codegen rejects the three-item `Relayed::Kind`
  behind that iterator type (`BUG: ... has no type`). Recorded in the class comment.
- Evidence: `spec/crig/serve/{writer,pull_protocol,serve_inline,reply}_spec.cr` (the writer's
  origin-first stream, origin-stated provider, run folding and cut-reply label),
  `spec/crig/streaming/relayed_spec.cr` (origin first, fold origin taken, label kept without
  one) and the full suite (5,443 examples).

## 7C — the legacy slot writer retired (complete)

- `Turn`'s slot/pending writer is deleted with its `Wire::Out` doors: the text/reasoning open,
  write and end calls, `reasoning_block`, the call open/push/close/abandon calls, `write_call`,
  `write_image`, `call_fragment` and every pending-call door, plus the v0.43-only `Pending`,
  `Seal` and `IfMalformed` types and their files.
- The three spec decoders on the slot doors now use the indexed protocol
  (`fresh_index`/`open`/`push`/`finish`/`restate`/`write_content`/`run`), the out-of-tree vendor
  decoder maps its own frame indices onto writer indices, and
  `spec/crig/operation/completion_spec.cr` states the pinned writer contract (including a
  malformed call kept with `invalid_arguments` instead of failing the reply).
- `spec/crig/operation/pending_calls_spec.cr` retired with the API it described; its cells live
  in `spec/crig/operation/indexed_writer_{spec,lifecycle,sequence,routing}_spec.cr`. Two ledger
  refs were re-pointed from it to the routing spec.
- `Turn#close_open` is the indexed run closure (the active run completes, everything else is cut
  short), and `@open_text`/`@open_reasoning` remain the fold's partial state.

## 7D — agent stream item contracts (complete)

- `Crig::MultiTurnStreamItem` carries the pinned member set — `StreamAssistantItem`,
  `ToolCall`, `ToolExecutionCommitted`, `ToolResult`, `CompletionCall`,
  `ModelTurnRetried`, `FinalResponse` — and the v0.43-only `StreamUserItem` is gone.
- The item has a JSON door in both directions: `["type"]` names the member with the pin's
  camelCase spelling, and each payload is nested under its member key (serde flattens
  internally tagged newtype variants; nesting cannot collide with the tag, which is this
  port's recorded encoding decision).
- `PromptResponse` gained its wire form (usage, completion calls, transcript, content; its
  `output` is derived from the content's text parts as the pin derives it, and the port's
  `response_metadata` stays off the wire) and `StreamedAssistantContent` gained the item
  wire form for every kind a run emits (a typed `final` payload has none).
- The runner reports the new members: `StreamToolCalls` at the committed turn (one
  `ToolCall` per routed call), a `ToolResult` per executed result, a
  `ToolExecutionCommitted` per call, and `ModelTurnRetried` when a hook rejects a streamed
  turn (`settle_streamed_turn` now returns the retried turn for the stream to report).
- Guards: `spec/crig/agent/non_exhaustive_guard_spec.cr` walks the item kinds with their
  wire tags, every `InvalidToolCallAction` action and every `PromptError` failure, and
  states the `StreamedTurnEvent` absence with the port's `StreamItem` vocabulary. The
  per-member round trips and refusals live in
  `spec/crig/agent/multi_turn_stream_item_spec.cr`.
- Registered divergence: the `StreamAssistantItem` payload stays the port's typed
  `StreamedAssistantContent` until the agent stream yields core `Item(StreamEvent)`s
  (Phase 8, the legacy model stream API); the pinned `ToolExecutionCommitted` reports the
  model's call, not a dispatch-patched rewrite (the patch is reflected in the result).

## 7E — persisted runtime envelopes and malformed dispatch (complete)

- `AgentRun`'s envelope is the pinned `RUN_FORMAT` 2 with every step-machine field, budget,
  accounting/retry counter, native message and pending call, the skipped results, the parked
  turn head and the finish; the reader dispatches on raw tokens so a nested full-width `UInt64`
  survives, and `OneOrMany.new(pull)` reads each element raw for the same reason. Another
  format is refused by name. `response_metadata` stays off the envelope (per-turn bookkeeping).
- The malformed-dispatch policy is the pin's: `AgentRun#malformed_tool_call_context` offers a
  known-name malformed call to the invalid-call hook (through
  `StepEvent.invalid_tool_call`, which carries the reason), `count_malformed_tool_calls` caps
  consecutive malformed turns, and the runner answers per `answer_malformed_tool_call` (safe
  feedback by default, retry/skip/stop per the hook, fail/repair as a completion error). The
  call never executes.
- Evidence: `spec/crig/agent/run_serialization_spec.cr`,
  `spec/crig/agent/malformed_dispatch_spec.cr` (including a native HTTP case over the Responses
  unary route), with `spec/crig/agent/native_stream_round_trip_spec.cr` and
  `spec/crig/completion/stored_history_offsets_spec.cr` green.

## Evidence

- Phase 7 execution: 7A–7E, each its own `port:` commit.
- Gates at the 7E commit: `make format`, `make lint` (790 files), `make test` (5,451 examples),
  `make inventory` (4,066 rows), plus `crystal build src/crig.cr --no-codegen`.
- Gates at the 7A commit: `make format`, `make lint` (793 files), `make test` (5,443 examples),
  `make inventory` (4,066 rows), plus `crystal build src/crig.cr --no-codegen`.
- 7A specs: `spec/crig/streaming/{delivered,event,transcript_round_trip}_spec.cr`,
  `spec/crig/json_utils/partial_arguments_spec.cr`,
  `spec/crig/providers/openai/responses_api/websocket_conformance_spec.cr`.
