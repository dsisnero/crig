# Gemini native Interactions round trips (6B.5)

**Status: complete — 2026-12-03.**
Pin: rig-core v0.44.0 (2d1071e0e0c602f994e9d6cfd8cf5faea6f53650).

## Completed feature

**Implementation and verification complete.** Native target/preparation,
raw step encoding, indexed decoding and endpoint options replace the old typed
stack on both wires. Whole, streamed, stored and resumed public consumers are
covered, including a real streamed agent tool, saved native history, partial
recovery and cursor encoding. Twenty exact missing rows close; `usage_of` keeps
its Phase 9 full-width owner and remains missing. Inventory passes (4,066 rows:
3,551 ported / 167 divergences / 348 missing; triage ceiling 342).

The original history/streaming/options/extension fixtures and all 13 applicable
Interactions cassette files pass. Successful DELETE responses in the stateful
chain cassette are resource deletions, not completion documents. Native
citations cover URL/file/place annotations with byte offsets. Unknown content
and unexpected types survive the raw reader; only stopped steps supply native
items, and open partials require explicit continuation. The retired request,
content/step/delta/event converters, positional planner, metadata envelope and
Gemini issuer have no production consumer. Four live extension types are split
into focused files. Both Interactions examples and their assertions use raw JSON.

The shared agent request builder/call path now accepts native call/stream models
directly; the Interactions client keeps its existing native Driver door, with no
new provider adapter. Existing model adapters retain their own output-capability
answers. Unary and streamed actual HTTP consumers verify native next-turn bytes.

Preflight semantic search found the old wire/decoder and drove replacement.
DeepWiki was used for the actual upstream repo; the checked-in pin supplied the
contract. The final dead-code graph request did not return and was terminated; the
production caller/retirement audit therefore used direct source references.
Both create/read descriptors reach the target/decoder from the public client;
no Gemini issuer, typed step/content converter or positional helper remains.

Normal baseline gates passed (781 lint files, 5,680 examples, 4,066 inventory
rows). Final four gates and no-codegen build pass: 789 lint files, 5,700 examples,
4,066 inventory rows. The full suite first reached all 5,700 tests with zero
assertion failures but temporary-disk IO errors. After clearing only disposable
crig caches, verification used a new temporary 1 GiB RAM disk, debug symbols
disabled and completed compiler/probe objects cleaned as the suite progressed.
All assertions and compile probes ran unchanged, with localhost enabled.
The RAM disk was removed after verification. Retained logs:
`temp/verification/gemini-interactions-gates-2026-12-03.log` and
`gemini-interactions-build-2026-12-03.log` in that directory.

Next whole feature: [6C core storage and signoff](core-storage-phase6-signoff.md).
