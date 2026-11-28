# Landed feature history — part 6

**Status: archived snapshot (2026-11-28).** Historical figures and next steps
are preserved as recorded; resume only from [the live roadmap](../../parity.md).

- Phase 12 — **the two descriptors' tagged serde** (3 ledger rows), which
  completes the bus's DTOs: `FamilyDescriptor` (tagged `family`, a named field
  per variant) and `HandlerDescriptor` (key, family, and a layer stack omitted
  when empty). Two shape rules do the work: a tool's `embedding` and an embedding
  model's `dims` are the fields **omitted when absent** — a family that declares
  no dimension says nothing rather than `null` — while every other field is
  written; and `Memory`/`Retrieve` carry **no field at all**, so their whole
  descriptor is the tag. `ProviderCapabilities` landed with them as the
  completion variant's second field, and its serde states the same distinction
  once more: `composes_native_output_with_tools` is always written (a stated
  default, not an absence) while `rejects_forced_tool_choice` is omitted when
  false. The `to_json` tripped ameba's complexity ceiling at 15/12 and was split
  into one writer per family rather than disabled. Coverage:
  `spec/crig/effect/descriptor_wire_spec.cr` (9 cells), red first. Next: the
  observation log (48 rows).

- Phase 12 — **`EffectRecord`** (3 ledger rows), the first piece that is *about*
  a dispatch rather than a value: the request paired with its answer under one
  `EffectId`, a `HandlerKey`, the published `tool_output`, an optional kept
  transcript, a parent id and a scope. Its three wire rules come straight from
  upstream's attributes and all three are pinned: `tool_output` is a **required**
  key — explicit `null` records "nothing published", an omitted key is refused,
  because omission cannot establish whether an older recorder lost output —
  `events`/`parent`/`scope` are written only when they carry something, and the
  answer is serde's externally tagged `Result` (`{"Ok": …}` / `{"Err": …}`),
  which the port reads into an `Outcome | ErrorReport` union and refuses any
  other arm. It needed `ToolResultContext`, which landed with it: the durable
  snapshot of what a tool published (transparent slot document, keys held in the
  order a `BTreeMap` holds them, no inbound credentials or runtime scopes) plus
  the `ToolContext#result_context` producer, which closes a gap the ledger had
  registered. Coverage: `spec/crig/effect/effect_record_spec.cr` (9 cells), red
  first. Next: `FamilyDescriptor`/`HandlerDescriptor`'s tagged serde.

- Phase 12 — **`EffectKind`** (5 ledger rows), which completes both halves of
  the bus's vocabulary: a dispatch can now state a request and name its answer.
  Tagged `effect` with a named field per variant — a completion's `request` and
  `stream`, a tool call's `name` and `args` (its context stays off the wire), the
  four family payloads, and a custom effect's `kind` and `payload` — with the
  three questions upstream asks of every kind: `#family`, `#name` (a custom
  effect's own label, every other kind its family's, which is why a tool call
  names itself `tool_call` and a custom effect never names itself `custom`) and
  `#streams?` (true only for a streaming completion). A read-back requires every
  field its variant declares — including `stream`, where a `false` is a value and
  not an absence. Coverage: `spec/crig/effect/effect_kind_spec.cr` (5 cells), red
  first, porting upstream's `every_kind_round_trips_and_names_itself`,
  `custom_kind_label_is_a_plain_string_on_the_wire` and
  `retrieve_queries_round_trip`. Next: `EffectRecord`.

- Phase 12 — **`CompletionRequest`'s wire form**, the last prerequisite of
  `EffectKind`, and **two shapes it sits on**. The request is upstream's derived
  field set (`model`, `chat_history`, `documents`, `tools`, `temperature`,
  `max_tokens`, `tool_choice`, `additional_params`, `output_schema`), every field
  written and null where absent, with a read-back that requires every field as
  upstream's serde does. Two shape decisions were resolved rather than
  transcribed: the port's `preamble` and `provider_tools` are **not upstream
  fields** (a provider-hosted tool travels inside `additional_params.tools`), so
  they stay off the wire and a read-back starts without them; and `ToolChoice`'s
  `{"type":…}` shape — which the port wrote as `to_json` and which is a
  *provider* encoding, not the type's serde — is renamed `to_provider_json`, so
  `to_json` can be upstream's externally tagged spelling (`"auto"`,
  `{"specific":{"function_names":[…]}}`, with an unknown bare name refused). A
  third divergence fell out of the first: `Document`'s metadata was nested under
  an `additional_props` key where upstream **flattens** it into the document; no
  cell pinned the nested shape, so it now flattens. Coverage:
  `spec/crig/completion/completion_request_wire_spec.cr` (10 cells), red first.
  Next: `EffectKind` — the three accessors and the plain-string `Custom` label —
  then `EffectRecord`.

- Phase 12 — **`RetrieveQuery`, and the vector-search wire it needed** (3 ledger
  rows): the retrieval request (`query`-tagged `top_n`/`top_n_ids` with the search
  under `req`) plus the two wire forms it sits on — `VectorSearchRequest` (every
  field written, null where absent, a field the document carries as `null` read
  back as absent, which is an `Option`'s reading) and **`Filter`, whose document
  shape was the port's own invention**. Upstream's filter serde is externally
  tagged with tuple variants (`{"eq": ["key", value]}`, `{"and": [lhs, rhs]}`);
  the port read `{"kind":"eq", …}` — a shape no cell pinned and no caller beyond
  the in-memory store's argument document, so it is **retired rather than kept
  beside a second contract**: upstream's shape is now the type's one wire form,
  in both directions, and the store's argument document follows it. Coverage:
  `spec/crig/effect/retrieve_query_spec.cr` (3 cells) and
  `spec/crig/vector_store/request_wire_spec.cr` (7 cells), red first. Next:
  `CompletionRequest`'s wire form — with its two recorded decisions (the port's
  `preamble`/`provider_tools` stay off the wire, and `ToolChoice` needs its
  provider encoding renamed before `to_json` can be the type's serde) — then
  `EffectKind` and `EffectRecord`.

- Phase 12 — **three of the bus's request payloads** (3 ledger rows):
  `EmbedInputs` (`modality`-tagged with the inputs under `inputs` — texts or
  image byte lists, with an unknown modality and a payload without its inputs
  both refused rather than read as an empty request), `RerankRequest` (the query
  plus the documents in input order) and `MemoryOp` (`op`-tagged, naming the
  conversation every variant carries and the messages only an append does, with
  an unknown op and a messageless append refused). They are the last payloads
  with no prerequisite; `RetrieveQuery` waits on the vector-search wire and
  `EffectKind::Completion` on `CompletionRequest`'s. Coverage:
  `spec/crig/effect/request_payloads_spec.cr` (10 cells), red first. Next:
  `RetrieveQuery` and the decision its `Filter` needs — upstream's is externally
  tagged with tuple variants while the port's `from_json_value` is the in-memory
  store's caller-facing argument format.

- Phase 12 — **`Outcome`, and the answer half of the bus is complete**: the
  tagged answer over all seven families, plus the **decision** it needed on
  record. Upstream's tag carries no `content`, so a *newtype* payload is
  flattened **beside** the tag (`{"outcome":"completion",…}`,
  `…"modality"…`, `…"memory"…`, `…"retrieved"…`) while a *struct* variant nests
  under its field (`result`, `payload`); a read-back strips the tag and hands the
  rest to the payload's own reader, so five payload types grew a `write_fields`
  beside their `to_json` (one writer, two envelopes) instead of a second copy of
  each shape. **The decision:** upstream's `Outcome::Completion` is not generic
  because its `raw` is a `serde_json::Value`; the port's `CompletionResponse(T)`
  is generic only to keep a typed raw payload, so the erased form is
  `CompletionResponse(JSON::Any)` — the instantiation `WireResponseMetadata`
  already takes — and a typed response crosses the bus through `#erased`, read
  back by `Crig::Completion.erased_response`. `CompletionResponse` gained the wire
  form that implies (upstream's field set, `provider_request_id` the only field
  dropped when absent, the transport's headers and raw body off the wire), and
  the three types that carry it moved to
  `src/crig/completion/completion_response.cr` rather than growing the monolith.
  Two rules the read-back had to state: the finish reason reconciles with the
  choice, and an empty identifier is no identifier (upstream `reported`). That
  last one exposed a real gap: `FinishReason`'s serde wrote a provider spelling
  **bare** where upstream writes `{"other": <spelling>}` — no caller existed, so
  it now matches upstream and refuses an unknown bare name. Coverage:
  `spec/crig/effect/outcome_spec.cr` (8 cells, including a faithful
  `every_outcome_round_trips` over all thirteen answers), red first. Next:
  `EffectKind` and the family request payloads, then `EffectRecord`.

- Phase 12 — **the tool result's wire form** (`ToolResult`, the bus's
  `Outcome::ToolResult` payload), and it brought a failure's own shape with it:
  upstream's serde is `#[serde(transparent)]` over a private disposition tagged
  `status`/`value`, so the result *is* the `{status, value}` envelope — the output
  for a success or skip, the whole `ToolExecutionErrorRepr` otherwise (every field
  but the source, which is live process state and does not cross a wire; `retryable`,
  `code` and `http_status` written as null rather than dropped). Two details are
  load-bearing: **the tag is not the telemetry status** — a refusal reports
  `denied` from `status_name` and `refused` on the wire — and **a read-back takes
  its disposition from the tag**, not from the payload's refusal flag, so a payload
  that says `error` stays an execution error. A failure built without an explicit
  presentation writes its message as the model-visible output, which is upstream's
  constructor invariant. Coverage: `spec/crig/tool/result_wire_spec.cr` (8 cells,
  including a faithful port of upstream's
  `tool_result_wire_form_keeps_status_and_error_fields_but_not_source`), red
  first. The two ledger rows that gate said `missing` while the port already
  covered them (`tool_output_rejects_an_empty_wire_list` and this one) now say
  `ported`. Next: `Outcome`, which alone still needs the decision on how a
  normalized `CompletionResponse(T)` crosses the bus, and `CompletionResponse`'s
  wire form.

- Phase 12 — **the tool output's wire form** (`ToolOutput`, which the bus's
  `Outcome::ToolResult` sits on). Upstream's serde is custom in both directions:
  the output *is* its content list with no wrapper, and a read-back goes through
  the constructor, so an empty list is refused at the boundary exactly as at
  construction. The port had no `to_json` at all. Coverage:
  `spec/crig/tool/output_wire_spec.cr` (4 cells — one item, every item in order,
  the read-back, and the empty-list refusal), red first. Next: `ToolResult`'s own
  shape (`{status, value}` over this), then `Outcome`, which still needs the
  erased-response decision and `CompletionResponse`'s wire form.

- Phase 12 — **the rerank reply's wire form** (`RerankResponse`, the bus's
  `Outcome::Reranked` payload). Like the embedding replies, the port's type
  carried a `raw` and a stamp but no serialization, so the shape landed with
  upstream's rules: `model` written even when absent, the two request ids and a
  null `raw` omitted, the usage reporting only the counters the provider sent,
  and a read-back restoring every field. Coverage:
  `spec/crig/rerank_response_wire_spec.cr` (3 cells), red first. `Outcome` still
  needs one decision — how a normalized `CompletionResponse(T)` crosses the bus —
  and two more payload wire forms (`tool::ToolResult` and that completion
  response); `EffectRecord` then waits on `EffectKind`, the request half.

- Phase 12 — **the embedding answer** (`EmbedOutputs`, plus the wire form of the
  two reply types it carries). `EmbedOutputs` is the `modality`-tagged answer to
  an embedding request: text embeddings or image embeddings, nested under
  `response`, never both, in both directions. It could not land alone — the
  port's `Embeddings::EmbeddingResponse` and `ImageEmbeddingResponse` carried a
  `raw` and a stamp but **no serialization** — so upstream's field set landed
  with it: `model` is written even when absent (upstream's `#[serde(default)]`
  without `skip_serializing_if`, so a reader always finds the key), the two
  request ids and a null `raw` are omitted, and the usage block reports only the
  counters the provider sent. Coverage: `spec/crig/effect/embed_outputs_spec.cr`
  (7 cells — the field set, the read-back, the raw payload, the image reply's
  same shape, and each modality's tag), red first. Next: `Outcome`, which alone
  still needs a decision on how a normalized `CompletionResponse(T)` crosses the
  bus.

- Phase 12 — **two answer payloads** (2 more bus rows): `RetrievedDocuments`
  (`retrieved`-tagged, a scored answer carrying `(score, id, document)` triples
  and an id answer `(score, id)` pairs — the tuple is what the wire spells, so
  the port keeps it) and `MemoryOutcome` (`memory`-tagged
  loaded/appended/cleared, where only a load carries a payload and a load
  without its messages is refused rather than read as an empty history). Both
  read their own wire shapes back. Coverage:
  `spec/crig/effect/outcome_payloads_spec.cr` (5 cells), red first. Next:
  `EmbedOutputs`, which needs `Embeddings::EmbeddingResponse`'s wire form first.
