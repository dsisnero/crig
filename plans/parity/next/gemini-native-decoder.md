# Next feature: Gemini GenerateContent indexed native decoder

**Status: complete (2026-11-30).** The configured reader and candidate citations
landed in slice 36. Full UInt64 provider numeric boundaries remain explicit
Phase 9 debt; their exact rows are unclaimed. Next:
[original writer lifecycle](indexed-writer-lifecycle.md).

The recipe below records the completed slice scope. Phase 6 slice 36, after native target/encoding slice 35.
Read `plans/parity.md` first. Preserve unrelated `.env.enc.json` and `shard.lock`.
Pin: rig-core v0.44.0 (`2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`).

## Resume and first red proof

Run the four gates with `CRYSTAL_CACHE_DIR=/private/tmp/crig-gate-cache` and
localhost mock-server access; never overlap compiles in the same cache. The
entrypoint owns the final gate counts. Repeat a scoped semantic sweep over
Gemini and read every relevant ledger source/spec reference before editing.

First red proof: a real configured unary reply containing an unknown part kind
and unknown fields on text/calls must preserve them as native items and replay
them unchanged on the originating model. Exercise the actual streamed path too;
synthetic native attachments in the encoder specs are not decoder evidence.

## Files to open first

- `src/crig/providers/gemini/wire/generate_content_decoder.cr`: the configured
  path still reads typed `GenerateContentResponse`/`Part`, uses positional
  writer slots and issuer/signature extras. Replace it in place.
- Pinned `vendor/rig/crates/rig-core/src/providers/gemini/streaming.rs`:
  `GenerateContentDecoder::{classify,decode,eof,end,close,open,part}` and
  `merge_part`. Read the indexed content lifecycle, late signatures and
  candidate metadata behavior before designing a reader.
- Pinned `providers/gemini/completion/tests.rs`, especially
  `every_part_kind_survives_decode_and_replay`,
  `a_trailing_thought_signature_joins_the_text_it_follows`,
  `candidate_metadata_reaches_streamed_raw` and original history cells.
- `spec/crig/providers/gemini/wire/{generate_content_decoder,generate_content_document}_spec.cr`
  and the existing thought/signature/finish/refusal specs. Read ledger refs;
  many old cells are already ported under a different name.
- `src/crig/wire/out.cr`, `operation/turn.cr`, shared native/citation types;
  Chat/Responses/Messages raw indexed decoders show the adopted writer pattern.

## Keep green and completion boundary

The configured REST wire now uses `GenerateContentReplayTarget`,
`GenerateContentBody`, `GenerateContentParts` and `GenerateContentCache`.
`native_encoding_spec.cr`, `native_driver_spec.cr` and
`generate_content_replay_target_spec.cr` pin 24 request cases, including actual
driver captures in both modes. Preserve model-dependent call IDs, complete
native items, canonical fallback, signatures on text/reasoning/calls, per-role
media admission/relocation, system/documents, cached declarations and raw fields
merged after the CurrentTurn adjustment. Both modes report GenerateContent
telemetry. The extension safety-null replacement and automatic-cache tests must
stay green; prepared adjacent user messages merge, so caching needs actual turn
boundaries. BodyRewrite normalizes raw cache handles before merge and validates
the final body afterward.

Port the original decoder/history cells through real drivers before updating
their rows. Keep whole/streamed document parity, terminal facts/errors, unknown
modality/usage fields, executable/code result/opaque parts and late signatures
faithful to the pin. Use indexed Out for lifecycle and canonical citations where
the upstream does; do not add a second issuer-only or typed reader.

Interactions and public typed Gemini consumers are explicit Phase 9 follow-ups
in `plans/v44.md`, with standing files and specs. Vertex/gRPC shared-policy reuse
is audited there; companion-crate scope/adoption belongs to Phase 15.
No Vertex consumer or generic Gemini route dispatcher exists in this port yet;
do not infer their adoption from direct REST captures. Remaining legacy streams
and both global adoption guards stay open until their actual consumers migrate.

Finish the four gates plus `crystal build src/crig.cr --no-codegen`, exact ledger
evidence, all three live plans and the next bounded handoff; commit atomically.
