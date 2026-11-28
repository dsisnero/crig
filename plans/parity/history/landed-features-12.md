# Landed feature history — part 12

**Status: archived snapshot (2026-11-28).** Historical figures and next steps
are preserved as recorded; resume only from [the live roadmap](../../parity.md).

- Phase 13 — the ledger's `WireIds` and adapter-pairs triage, and the four gaps
  it uncovered. Thirteen rows became `ported`: the `WireIds` family
  (`providers/internal/wire_ids.rs`, already in
  `src/crig/providers/internal/wire_ids.cr` with
  `spec/crig/providers/internal/wire_ids_spec.cr`), and the four
  `full_request_preserves_typed_tool_pairs_across_turns` cells, which were
  **not** stale — porting them (upstream `wire_ids/tests.rs`'s
  `adapter_request`/`assert_adapter_pairs` as `spec/support/adapter_pairs.cr`,
  driven through Anthropic's Messages wire, Cohere's Chat wire, Gemini's
  Interactions builder and OpenAI's Responses wire in
  `spec/crig/providers/adapter_pairs_spec.cr`) fixed real divergences: a
  replayed Responses call states the provider's `call_id`/`fc_…` item id or
  rig's wire id instead of refusing a call with no provider identity
  (`OpenAI.function_call_identity`, `ToolResult#wire_call_id`) and writes `id`
  only for a native `fc_…` id; a Gemini tool result is answered by
  `call.wire()` instead of refused; Gemini's Interactions builder splits history
  system messages into `system_instruction` and runs `WireIds` over its turns;
  and `Content#to_json` writes variants inline (`#[serde(tag = "type")]`)
  instead of nesting them under a second object. A new
  `spec/crig/ledger_triage_spec.cr` ratchets the re-base's own triage markers
  (1,293 → 1,246). Next: the rest of the ledger's triage, a family at a time.

- Phase 9 — the OpenAI Chat wire's stored form, the last piece of the
  wire-storage thread. `ChatWire` held its dialect's facts as separate fields —
  the provider's name, base URL, quirks, the host's headers, the request-id
  header, the sub-route and Azure's `api-version` — so storing it would have
  written a credential. It now holds `OpenAIConfig` and derives all of them,
  builds the headers inside `encode` (the configuration's first, then a host
  envelope stamped with `with_headers`, the port's stand-in for upstream's
  `encode_with_headers` closure), and stores upstream's field set
  `{provider, model, strict_tools, tool_result_array_content, prompt_caching}`.
  The 12 legacy dialect providers that build it gained a `#config` returning
  `OpenAIConfig.with_key(dialect, credential).with_base_url(...)` — Azure maps
  its key/Entra child to an auth header and carries `api-version`, Hugging Face
  carries the sub-route — and `OpenAI::CompletionModel` now reads its wire from
  `CompletionsClient#config`, retiring the three `supports_*` flags it
  duplicated from the dialect. Coverage:
  `spec/crig/providers/openai/wire/wire_storage_spec.cr` (two new cells: the
  stored shape with reload-and-re-encode parity, and the calling client's
  envelope staying out of the stored form), plus the `chat_*` wire cells, the
  dialect provider cells and the cassette cells, which now build their wires
  through a configuration (`spec/support/chat_wire.cr` states a dialect inline
  for the cells that need one outside the registry). Next: the ledger's
  remaining triage (Phase 13's first sub-item).

- Phase 8 — the cache book's I/O. `CacheBook#prove` keeps a checkpointed lease
  only if Google still has a cache under that name whose display name ends with
  the lease's short digest — otherwise the lease is forgotten as `Lost` — and
  `#close` deletes everything still held and retires it, counting a `403`/`404`
  as already deleted and warning on any other failure. Both take the port's
  `CachedContentClient` instead of upstream's transport-generic
  `Model<CachedContents, T>`, since it already owns its transport.
  `ProviderError#cache_expired?` was added for the "already gone" test, beside
  the existing `retryable?`/`refusal?` predicates. Coverage:
  `spec/crig/providers/gemini/caching/cache_book_io_spec.cr` (3 cells against a
  stub resource client). Next: the `Caching` transport that applies a plan.

- Phase 8 — Gemini's cache book, the decision half of automatic caching.
  `AutoCache` pins the policy (TTL 3,600s, implicit floor/ceiling 4,096/16,000,
  minimum cache 1,024 tokens, minimum gain 256, cached-read 0.1, storage
  0.5/0.75 an hour); `CacheEvent`/`CreatedCache`/`CacheReport` are what the book
  emits, with `to_cache_cost` billing created tokens as writes plus token-hours.
  `CacheBook#plan` is upstream's ski-rental: a prefix cache is made only once a
  second conversation shares the prefix (a cache read once never pays); a
  conversation cache rolls once the input premium covers the new cache and its
  storage, holding everything but the newest content; above the implicit ceiling
  while implicit caching serves the book stays inline instead of paying twice;
  a refused creation is not retried until the line grows past it by `min_gain`;
  and a cache that would expire before the line's next call is extended (twice
  the longest gap, capped at 81 minutes). Coverage:
  `spec/crig/providers/gemini/caching/cache_book_spec.cr` (12 cells on an
  injected clock). Next: the `Caching` transport, which applies a plan and adds
  `prove`/`close`.

- Phase 8 — Gemini's automatic-cache request math. `Caching::RequestBody` reads
  a `generateContent` body's bytes and nothing else: `parse` separates the
  prefix (`systemInstruction`, `tools`, `toolConfig` in their fixed order), the
  contents and the rest, keeping each value's **exact source bytes**;
  `digests` hashes the model and prefix once and then each content boundary, so
  a request finds the longest cache the book already holds; `estimate` counts
  tokens as bytes over four after scrubbing thought signatures; `is_user_text`
  tells a user's new turn from a tool result; and `stripped`/`cache_body` build
  the two bodies a cached request needs, in upstream's field order. Upstream
  takes raw values from serde; the port scans them in `Caching::RawJSON`,
  because `JSON::PullParser#read_raw` re-emits what it parsed rather than the
  source span. Coverage:
  `spec/crig/providers/gemini/caching/request_body_spec.cr` (11 cells, written
  as characterization from the Rust — upstream ships no unit tests for the
  file). Next: the stateful `CacheBook`, then the `Caching` transport.

- The parity ledger is re-based on the pinned v0.43 tree and gated. It had been
  keyed to `v0.42.0` while the target was v0.43.0, so only 39% of its rows
  matched: 2,362 named symbols v0.43 no longer had, and 2,188 v0.43 symbols had
  no row at all. The re-base carried 1,622 rows untouched, recovered 807 as
  moves (`Moved upstream in v0.43: was <old id>`), marked 1,293 `missing` with a
  triage note, and dropped the 2,272 rows belonging to deleted v0.42 symbols —
  their record is `v43_delta_triage.tsv` plus git history. `crystal_refs` were
  repaired as well: absolute paths from the old checkout made repo-relative, `-`
  placeholders dropped, and 379 rows whose only evidence was the split
  `spec/crig_spec.cr` demoted to `in_progress` with the reason written into the
  row. `make inventory` now runs `check_port_inventory.sh`, which fails on a
  duplicate/invalid row, a stale id, an unmentioned upstream symbol, **and** a
  `crystal_refs` file that does not exist; it is part of the Definition of Done
  and the gate baseline. The same check and the current-state-ledger rule went
  into the `crystal_forge` skills (`472c645`), where the checker had the same
  blind spot.

- Phase 11 — provider-response normalization lands, closing the phase. All three
  upstream `provider_response_tests.rs` files are ported
  (`spec/crig/{transcription,image_generation,audio_generation}/provider_response_spec.cr`),
  each pinning the same four shapes through the unified `ProviderError`: a
  preserved JSON body with no status, a transport rejection keeping its
  status/body/JSON, and the two variants (a provider diagnostic, an unrelated
  `Response`) that report no reply at all. The three retirement commits had left
  the inventory naming 22 retired files (`*_model.cr` adapters, their specs, and
  the deleted `media_error_spec.cr`); those pointers are re-pointed at the live
  media factories, media cells and the new provider-response specs. Phase 13's
  ledger item now states the remaining debt exactly: 522 rows still name the
  long-split `spec/crig_spec.cr`.

- Phase 11 — the audio-generation capability traits are retired, closing the
  item. `Crig::AudioGenerationRequestBuilder` is model-free
  (`new(text, voice)`, speed defaulting to 1.0, as upstream), callers hand the
  built request to the model's `call`, and `send`/`send_async` went with the
  trait. Retired with them: `Crig::AudioGenerationModel`/`…Dyn`/`…Handle`,
  `Crig::AudioGenerationClient(M)`/`…ClientDyn`, the dynamic builder's audio
  arm, the six providers' `audio_generation_model` adapters, and
  `Crig::AudioGenerationError` (nothing raised it once the adapters went).
  xAI's `TTS_1` id moved to `xai/model_ids.cr`, since its adapter file was the
  constant's last home. `spec/crig/media_error_spec.cr` retired whole — its
  subject was the three legacy media errors, and `ProviderError`'s header
  retention is pinned by Phase 4's cells. **No legacy media model trait
  remains** at that point; provider-response normalization followed in the next
  commit.

- Phase 11 — the image-generation capability traits are retired too, the same
  way as transcription's. `Crig::ImageGenerationRequestBuilder` is model-free
  (`new(prompt)`, dimensions defaulting to 256x256, as upstream), callers hand
  the built request to the model's `call`, and `send`/`send_async` went with the
  trait. Retired with them: `Crig::ImageGenerationModel`/`…Dyn`/`…Handle`,
  `Crig::ImageGenerationClient(M)`/`…ClientDyn` and its
  `custom_image_generation_model` helper, the dynamic builder's image arm, the
  providers' `image_generation_model` adapters, and `Crig::ImageGenerationError`
  — Venice's port-era `to_crig_response` was its last raiser, and upstream's
  Venice reply is a typed document with no conversion. Coverage:
  `spec/crig/image_generation_spec.cr` and `spec/crig/request_builder_spec.cr`
  (now pinning upstream's default dimensions), the per-provider media cells, and
  the three image examples driving the model-free builder through real wires.
  Next: audio generation, the last family.

- Phase 11 — the transcription capability traits are retired. Upstream v0.43
  has none: a client's factory returns `Model<Op>`, and the request builder
  names no model. So `Crig::TranscriptionRequestBuilder` is model-free
  (`new(data)`, `load_file`, the setters, `build`), callers hand the built
  request to the model's `call`, and the trait, its `*Dyn`/`*Handle` twins,
  `Crig::TranscriptionClient(M)`, the dynamic builder's transcription arm, the
  eight providers' `transcription_model` adapters and `Crig::TranscriptionError`
  all went with it. What stays: the providers' `transcription(model)` factories,
  `TranscriptionResponse`, and the port-era dynamic `Client::Builder`/
  `Capabilities` surface, whose transcription arm is simply gone. Coverage: the
  builder table plus the per-provider media cells, with the example spec driving
  the model-free builder through a real wire. Next: the same for image, then
  audio.

- Phase 11 — Gemini transcribes and generates images on wires of its own.
  Both are `POST /v1beta/models/{model}:generateContent?key=…`: transcription
  sends the audio inline, base64-encoded, under a transcription system
  instruction (with `additional_params` as the generation config and a request
  temperature outranking it); image generation sends the prompt as a text part
  with `responseModalities: ["IMAGE"]` and the aspect ratio the dimensions
  imply, deep-merging `additional_params` last. The decoders read the first
  candidate's visible text and first non-thought image part, stamping the
  reply's `modelVersion`/`responseId` and Gemini's normalized usage. Two shared
  shapes grew to match upstream: `GenerationConfig#response_modalities` with the
  `ResponseModality` enum, and `Part` now serializing `thought: false` rather
  than omitting it. Upstream's test files are ported whole (the recorded
  `generateContent` request, the image body and its additional-params
  override, the first-non-thought-image decode, the text-only rejection, the
  blocked-prompt document and the recorded nano-banana reply) plus four
  integration cells. One narrow, documented divergence: the audio MIME type
  comes from a container table with upstream's `audio/mpeg` fallback instead of
  the `mime_guess` crate. Next: retire the compatibility traits.

- Phase 11 — Hugging Face, the last `openai_vendor!` media provider, runs
  transcription and images on the shared wires. `config` carries the sub-route;
  `model_is_modality_path` addresses the model as `{base}/{model}`, and the
  wire's `modality_uri` refuses every backend but `hf-inference` with
  `"<endpoint> endpoint is not supported yet for <route>"` (the legacy models
  duplicated that gate by hand). Retired as upstream's own shapes: the v0.42
  `{"inputs": base64}` transcription body (upstream sends the shared multipart
  body, model field included), the `/hf-inference/models/` prefix on modality
  URLs (upstream resolves `{base}/{model}`), and the now-unused
  `HuggingFace::ApiResponse` reader. Coverage:
  `spec/crig/providers/huggingface/client_media_spec.cr` (4 cells), the router
  path cell realigned, and Phase 4's Hugging Face error cell on the unified
  `ProviderError`. Next: Gemini's own media wires.
