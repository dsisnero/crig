# Rust test-harness divergence

`vendor/rig/crates/rig-core/src/test_utils/` is compiled only for Rig's Rust
test suite. It provides Rust-specific mock HTTP clients, mock completion and
stream types, trace-isolation helpers, and canonical-fixture drivers. These
are not `rig-core` product APIs.

Crystal uses `spec`, `HTTP::Server` loopback fixtures, and provider-isolated
test helpers instead. Duplicating Rust-only harness types would add a public
surface with no user-visible behavior. The corresponding port-inventory rows
are therefore intentional divergences. Each product behavior exercised by the
Rust harness remains covered by a Crystal spec; this decision only excludes
the harness implementation itself.

Rust compiler-specific cells in `vendor/rig/crates/rig-core/tests/` likewise
need individual divergence rationales. This is not a blanket exemption for
source guards: v0.44's serde wall is ported in `spec/crig/serde_wall_spec.cr`,
and the triage/WARN guards in `spec/crig/driver_adoption_spec.cr`; the remaining
runtime/replay cells are registered in `plans/v44.md`, Phase 6 (they require
its native provenance/replay APIs). Crystal's
separate `src/` and `spec/` trees need no Rust `cfg(test)` item/module stripping; those four scanner
self-tests retain that specific rationale in the ledger.

`vendor/rig/crates/rig-core/src/wasm_compat.rs::Elapsed` is likewise a
Rust/WASM scheduling helper. Crystal's runtime already supplies elapsed-time
measurement uniformly and does not expose a separate target-dependent wrapper;
the three compatibility marker modules are ported in
`src/crig/wasm_compat.cr`.
