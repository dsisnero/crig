# Development

## Baseline loop

```bash
make install   # shards install
make update    # shards update
make format    # crystal tool format --check src spec
make lint      # ameba src spec
make test      # crystal spec
make clean     # remove temp/, .crystal-cache/, and built examples
```

`ameba` and `crystal spec` compile the whole project, so give them long
timeouts. `CRYSTAL_CACHE_DIR` defaults to `temp/crystal-cache` via the
`Makefile`; keep scratch data under `./temp`, which is git-ignored and cleared
by `make clean`.

## Environment

The gates need no credentials: every spec that exercises a `from_env` stubs its
variables for the duration of the example, so `make format`, `make lint` and
`make test` pass on a machine with no keys at all. Never add a spec that reads a
real key.

A live probe — an `examples/*.cr`, a manual `from_env` call, or a request against
the real API — does need the provider's variable exported. Put it in `~/.zshenv`
(zsh sources that for every shell, login or not) so a fresh login shell has it.
Each provider names its own variable in its config or wire (`api_key_env` on the
dialect), and the recently landed families read:

| Provider | Variable |
| --- | --- |
| typesafeai (Jev) | `JEV_TOKEN` (a blank value is refused) |
| Cohere | `COHERE_API_KEY` |
| VoyageAI | `VOYAGE_API_KEY` |
| Anthropic | `ANTHROPIC_API_KEY`, `ANTHROPIC_BASE_URL` |
| Gemini | `GEMINI_API_KEY` |
| Azure | `AZURE_API_KEY` or `AZURE_TOKEN`, `AZURE_ENDPOINT`, `AZURE_API_VERSION` |

## Upstream relationship

`crig` is a Crystal port of Rig's `rig-core` crate, not a loose wrapper around
provider HTTP calls.

- Upstream repository: `https://github.com/0xPlaygrounds/rig.git`
- Vendored checkout: `vendor/rig` (git submodule, see `.gitmodules`)
- Crate under port: `vendor/rig/crates/rig-core`
- Pinned upstream: `2d1071e0e0c602f994e9d6cfd8cf5faea6f53650` (`v0.44.0`)
- Previous baseline: `654567eb64274fca00cab86cdd32c86b9913769e` (`v0.43.0`)

Upstream Rust behavior, tests, and fixtures are normative. Crystal may use
Crystal-appropriate structure, but the public API, serialization, errors, and
observable provider behavior must match the upstream contract wherever it is
reachable from `rig-core`. Every intentional divergence is recorded in
`plans/parity.md` or `plans/inventory/` with its upstream source reference and
an observable-behavior rationale.

The one global architectural adaptation is concurrency: Rust uses
async/futures, while `crig` uses fibers and channels. Do not add further
adaptations without documenting them.

## Project structure

- `src/crig/client/` — generic client infrastructure, provider builder traits
- `src/crig/completion/` — message types, request/response, usage, cache cost
- `src/crig/wire/`, `src/crig/driver/`, `src/crig/streaming/` — the v0.43
  wire/driver layer and typed stream vocabulary
- `src/crig/agent/` — agent builder, prompt requests, streaming multi-turn
  loop, hooks
- `src/crig/embeddings/`, `src/crig/vector_store/` — embeddings, distance
  metrics, vector stores
- `src/crig/providers/` — provider implementations with request/response
  conversion
- `src/crig/tool/` — tool definitions, tool servers, MCP integration
- `src/crig/pipeline/`, `src/crig/loaders/`, `src/crig/memory.cr`,
  `src/crig/evals.cr` — pipelines, document loaders, memory, evaluations
- `plans/` — parity roadmap (`parity.md`), per-area plans (`parity/*.md`), the active checklist (`v43.md`),
  and the inventory ledgers under `plans/inventory/`
- `spec/` — specs mirroring `src/` paths; ported fixtures under
  `spec/fixtures/`

## Porting workflow

1. Pick the next item from `plans/parity.md` (or the first unchecked item in
   `plans/v44.md`).
2. Read the upstream source and nearest upstream tests under
   `vendor/rig/crates/rig-core`.
3. Write the failing Crystal spec first, watch it fail, then implement.
4. Update `plans/inventory/rust_port_inventory.tsv` before or alongside the
   implementation.
5. Run `make format`, `make lint`, `make test`, and `make inventory`.
6. Refresh the **Where we are** block in `plans/parity.md`, check the item in
   `plans/v44.md`, and commit one atomic `port:` commit.

## Parity scripts

```bash
./scripts/ensure_parity_plan.sh . vendor/rig/crates/rig-core rust auto 0
./scripts/check_port_inventory.sh . "" vendor/rig/crates/rig-core rust   # same as `make inventory`
./scripts/check_source_parity.sh . plans/inventory/rust_source_parity.tsv vendor/rig/crates/rig-core rust
./scripts/check_test_parity.sh . plans/inventory/rust_test_parity.tsv vendor/rig/crates/rig-core rust
./scripts/verify_parity_adversarial.sh . vendor/rig/crates/rig-core rust 'crystal spec' 'cargo test -p rig-core'
```
