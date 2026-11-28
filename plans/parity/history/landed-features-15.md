# Landed feature history — part 15

**Status: archived snapshot (2026-11-28).** Historical figures and next steps
are preserved as recorded; resume only from [the live roadmap](../../parity.md).

- `26baa7e` Phase 9 — Anthropic's Messages-format dialect vocabulary and
  `AnthropicConfig`. `Wire::MaxTokens` (per-model vs one fixed ceiling),
  `Wire::Quirks` (`anthropic`/`gateway`), `Wire::Dialect` (identity plus quirks,
  stored as its registered name, refusing unknown and modified ones) and the
  five registered dialects (`ANTHROPIC`, `ZAI`, `MINIMAX`, `MOONSHOT`,
  `XIAOMIMIMO`) with `all`/`by_name` and `normalize_base_url`;
  `AnthropicConfig` (credential as a `Wire::Secret`, API root, version, betas,
  dialect) with `from_env_with`, its own `headers` and a stored form whose
  dialect is its name; `Anthropic::Client#config`/`from_config`; and
  `Anthropic.default_max_tokens_for_model` (upstream's per-model limits).
  Coverage: `spec/crig/providers/anthropic/wire/dialect_table_spec.cr` (7 cells)
  and `spec/crig/providers/anthropic/config_spec.cr` (10 cells), both red first.

- `02eb92b` Phase 9 — Gemini's storable configuration and redaction leg.
  `Gemini::GeminiConfig` holds the credential as a `Wire::Secret` and the API
  root, serializes to upstream's exact stored shape, reloads with no credential,
  re-takes one with `with_api_key`, reads `GEMINI_API_KEY`, and builds the
  family's two URIs (`uri` with `?key=`, `interactions_uri` without);
  `Gemini::Client#config`/`from_config` make it the client's storable form.
  Coverage: `spec/crig/providers/gemini/config_spec.cr` (9 cells, red first).

- `7ae11ae` Phase 9 — Cohere's storable configuration and redaction leg.
  `Cohere::CohereConfig` (credential as a `Wire::Secret`, API root, `from_env`,
  `with_base_url`, `with_api_key`, `post_request`) plus
  `Cohere::Client#config`/`from_config`; upstream's
  `a_serialized_config_carries_no_key_material` and the Cohere leg of
  `a_reloaded_wire_sends_no_credential_sentinel`, restated on the legacy client.
  Coverage: `spec/crig/providers/cohere/config_spec.cr` (9 cells, red first).

- `5d2c05d` Phase 9 — Copilot's legacy client and builder hold the session
  token as a `Wire::Secret`, which **closes the credential sweep**: every v0.42
  client the port keeps now redacts its credential and pins the rendering.
  Coverage: `spec/crig/providers/copilot_credential_redaction_spec.cr` (4
  cells, red first, including a `proxy-ep` token that still resolves the
  endpoint as a secret).

- `aaa2c0e` Phase 9 — ChatGPT's client, ext and builder hold the token as a
  `Wire::Secret` (`access_token`/`secret` are the accessors; `config` still
  hands the credential to the wire), and `oauth_authenticate` replaces both the
  client's secret and its ext. Coverage:
  `spec/crig/providers/chatgpt_credential_redaction_spec.cr` (3 cells, red
  first).

- `f6682e2` Phase 9 — the credential sweep's seventh family: Z.AI. Both of its
  spellings hold the key as a `Wire::Secret` — the OpenAI-compatible
  `Client`/`ClientBuilder`, and the Anthropic-compatible builder, which now
  hands its inner `Anthropic::Client` an `AnthropicKey`. Coverage:
  `spec/crig/providers/zai_credential_redaction_spec.cr` (4 cells, red first).
  ChatGPT's `access_token` is the sweep's last family.

- `047af46` Phase 9 — the credential sweep's sixth family: Xiaomi MiMo. Both of
  its spellings hold the key as a `Wire::Secret` — the OpenAI-compatible
  `Client`/`ClientBuilder`, and the Anthropic-compatible builder, which now
  hands its inner `Anthropic::Client` an `AnthropicKey`. Coverage:
  `spec/crig/providers/xiaomimimo_credential_redaction_spec.cr` (4 cells, red
  first). Two families remain: `zai`, `chatgpt`.

- `07af723` Phase 9 — the credential sweep's fifth family: MiniMax. Both of its
  spellings hold the key as a `Wire::Secret` — the OpenAI-compatible
  `Client`/`ClientBuilder`, and the Anthropic-compatible builder, which now
  hands its inner `Anthropic::Client` an `AnthropicKey`. Coverage:
  `spec/crig/providers/minimax_credential_redaction_spec.cr` (4 cells, red
  first). Three families remain: `xiaomimimo`, `zai`, `chatgpt`.

- `8ad9d71` Phase 9 — the credential sweep's fourth family: Gemini.
  `GeminiExt`, `GeminiInteractionsExt` and `GeminiApiKey` hold the key as a
  `Wire::Secret` (`api_key`/`value` are the accessors the `?key=` query and
  `x-goog-api-key` read), and the clients now hand the secret to each other
  instead of the exposed value. Coverage:
  `spec/crig/providers/gemini/credential_redaction_spec.cr` (5 cells, red
  first); the encoded request's rendering was already the verify wire's cell.
  Four families remain: `minimax`, `xiaomimimo`, `zai`, `chatgpt`.

- `0ec7f1a` Phase 9 — the credential sweep's third family: DeepSeek.
  `DeepSeek::Client` holds its key as a `Wire::Secret` (`api_key` is the one
  accessor; `default_headers` and the model lister's header call it) and its
  builder holds a `Wire::Secret?`, so neither states the token while the bearer
  header still reaches the request. Coverage:
  `spec/crig/providers/deepseek_credential_redaction_spec.cr` (3 cells, red
  first). Five families remain: `gemini`, `minimax`, `xiaomimimo`, `zai`,
  `chatgpt`.

- `2cbb637` Phase 9 — the credential sweep's second family: Cohere.
  `Cohere::Client` holds its key as a `Wire::Secret` (`api_key` is the one
  accessor and only `default_headers` calls it) and `Cohere::ClientBuilder`
  holds a `Wire::Secret?`, so neither the builder nor the client states the
  token while the bearer header still reaches the request. Coverage:
  `spec/crig/providers/cohere/credential_redaction_spec.cr` (3 cells, red
  first). Six families remain: `deepseek`, `gemini`, `minimax`, `xiaomimimo`,
  `zai`, `chatgpt`.

- `6b106b9` Phase 9 — the credential sweep's first family: Azure.
  `AzureOpenAIAuth` holds its api-key or Entra token as a `Wire::Secret`
  (`value` is the one accessor and only `headers` calls it), and
  `AzureOpenAIClientParams#api_key` is one too, so neither the credential, the
  parameters, the builder nor the client states the token while the `api-key`
  header and the Entra bearer still reach the request. Coverage:
  `spec/crig/providers/azure_credential_redaction_spec.cr` (5 cells, red first).
  Seven families remained: `cohere`, `deepseek`, `gemini`, `minimax`,
  `xiaomimimo`, `zai`, `chatgpt`.

- `c1e96be` Phase 9 — the credential sweep starts with the shared
  `Crig::BearerAuth`: it holds a `Wire::Secret`, so every client built from it
  (`openai`, `groq`, `mira`, `hyperbolic`, `moonshot`, `mistral`,
  `huggingface`, `voyageai`, `openrouter`, `xai`, `deepseek`, …) stops
  rendering its token, while `token` and `into_header` still hand it to the
  request. Coverage: `spec/crig/dyn_client_builder_spec.cr`'s two `BearerAuth`
  cells. The plan records the sweep's shape and the eight families still to
  convert.

- `9b1e89a` Phase 9 — Gemini reports upstream's `gcp.gemini` name. The constant
  (`PROVIDER_NAME`) is now the one label, and the reasoning `ISSUER` derives
  from it as upstream's `Issuer::from_static(PROVIDER_NAME)` does; every site
  that states a name names it — a completion response's `provider`, the
  interactions span and response, the internal completion helper, and the
  credential check's descriptor. The item's embedding/cached-content/
  interactions descriptors do not exist yet (those surfaces are legacy
  clients), so the item records them as waiting on their wires. Coverage: new
  `spec/crig/providers/gemini/provider_name_spec.cr` and the label assertions
  in `gemini/{main,reasoning_issuer,verify}_spec.cr`, which now read the
  constant.

- `2f94ec8` Phase 9 — VoyageAI's rerank wire (upstream
  `providers/voyageai/wire.rs`), the last wire the phase's deferred list owed.
  `VoyageAI::VoyageAiConfig` holds the credential as a `Wire::Secret` and the
  API root and serializes (so a host may store it);
  `VoyageAI::Wire::Rerank` posts the query, the documents, the model and the
  options the caller set (an unset option is absent — `false` is a value) and
  declares the 1000-document batch limit; `VoyageAI::Wire::RerankDecoder`
  reads a ranking or the error envelope Voyage answers a 200 with, which is
  raised as the preserved body. The legacy `RerankModel#rerank` keeps its
  surface but drives the wire, and **`RerankError` is retired** — a failed
  rerank is the unified `ProviderError`. `Driver::Model`'s unary path now
  enriches a decode failure with the reply's status, request id and headers
  (upstream `driver.rs`'s `enrich`), which is what lets a 200 error envelope
  report its status. Coverage: new
  `spec/crig/providers/voyageai/wire/rerank_spec.cr` (7 cells) plus the
  converted `voyageai_rerank_spec.cr`; inventory lists the config, wire,
  decoder, reply and the six upstream cells.

- `60f1fcf` Phase 9 — Gemini's credential check (upstream
  `gemini/model_listing.rs::VerifyKey`), which also unifies the corrupt-frame
  failure. `Gemini::Wire::VerifyKey` `GET`s `{base_url}/v1beta/models` with the
  `?key=` query the provider's other routes carry, framed `Whole` with an empty
  body; its decoder is upstream's `VerifyKeyDecoder` — a page carrying
  `models`/`nextPageToken` must decode (a non-list `models` is corrupt), any
  other valid body is skipped, and a success verifies with no body at all.
  `Gemini::Client#verify` drives it through `Driver::Model` + `HttpTransport`.
  Two vendor-fidelity fixes fell out: `Driver.triage` now raises
  `ProviderError.json` for a corrupt frame (upstream
  `Err(ProviderError::from(serde error))`) instead of the bare
  `JSON::ParseException`, and `Internal::Wire.decode_known` classifies a typed
  deserialization failure (`JSON::SerializableError`) as corrupt rather than
  letting it escape. Coverage: new
  `spec/crig/providers/gemini/verify_spec.cr` (8 cells, including the
  rendering that keeps method and path and never states the query credential)
  and `spec/crig/driver/driver_spec.cr`'s two corrupt-frame cells. Registered:
  upstream names Gemini `gcp.gemini`, the port says `gemini` in its
  descriptors, issuer and a response's `provider` — one atomic item recorded in
  Phase 9. Inventory: Gemini's `Client.verify` moved to `ported`, with rows for
  `VerifyKey`, `VerifyKeyDecoder` and `MODEL_PAGE_MARKERS`.

- `b25d96e` — two fidelity corrections to the landed redaction/report work:
  `MemoryError` states its kind as upstream's `#[error(...)]` does
  (`"Memory backend error: …"`, `"Memory policy error: …"`,
  `"Memory internal error: …"`), and `Anthropic::Client` splits its headers as
  upstream's `AnthropicConfig::headers` does, so the verify check sends exactly
  the credential, the version and the betas.

- `905ecab` Phase 9 — Anthropic's credential check (upstream
  `providers/anthropic/wire.rs::Verify`, `client/verify.rs`).
  `Anthropic::Wire::Verify` holds the client and `GET`s `{base_url}/v1/models`
  with `x-api-key`, `anthropic-version` and the betas — the Messages API's own
  model list, so the check spends no tokens — framed `Whole` with an empty body
  over `Crig::Operation::Verify` + `VerifyDecoder`. `Anthropic::Client#verify`
  drives it through `Driver::Model` + `HttpTransport` and lets `#verify` apply
  the verdict, so a 401/403 is `ProviderError`'s `InvalidAuthentication`
  (reply kept, never retried) and any other failure keeps its reply and retry
  verdict; the client includes `Crig::Client::VerifyClient`.
  `AnthropicKey` now holds its token as a `Wire::Secret`, closing a real leak —
  `Client#inspect` used to print `@token="sk-ant-…"` — while `token` still
  feeds the `x-api-key` header. Coverage: new
  `spec/crig/providers/anthropic/verify_spec.cr` (the check's method, path and
  three headers, the 401/403 verdict over a real reply, a 529 keeping its reply
  and `Retry-After` verdict, the encoded rendering keeping method and path and
  never the key, the client's rendering, and the `VerifyClient` contract).
  Inventory: `Client.verify` moves to `ported` and the wire gets its row.
  `make format`, `make lint`, `make test` (3017 examples) green.

- `0dc6a68` Phase 4 — credential and diagnostic redaction (#2546). A resolved token no
  longer renders anywhere: `ChatGPT::OAuth::AuthContext` and
  `Copilot::OAuth::AuthContext` hold their token as a `Wire::Secret`, so every
  rendering of the context — and of the field itself — is `[redacted]` while
  `expose` still hands the token to the client that stores it (one call site
  each). The rest of the value's contract was already in place and is now
  pinned as the item's coverage: `Wire::Secret` renders and serializes only the
  sentinel and reloads it as no credential, `Wire::Body` prints its shape and
  size, `Wire::Encoded` keeps the method and path and drops scheme, authority,
  query, headers and body, and the OpenAI family's config/wire round-trip
  property is asserted on both completion endpoints. Coverage: new
  `spec/crig/providers/oauth_context_redaction_spec.cr` (the two auth-context
  cells of `wire/secret/tests.rs`), plus `spec/crig/wire/secret_spec.cr`,
  `spec/crig/wire/encoded_spec.cr` and
  `spec/crig/providers/openai/config_spec.cr`. The Anthropic, Cohere and Gemini
  legs (their config round-trips and Gemini's `?key=` encoded-debug cell) are
  registered with Phase 9's wires. `make format`, `make lint`, `make test`
  (3011 examples) green.
