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

The same decision applies to `vendor/rig/crates/rig-core/tests/`: its
driver-adoption, macro-hygiene, identity-leak, and WebSocket conformance tests
inspect Rust crate internals and compiler behavior. Crystal covers equivalent
observable contracts in its focused specs but cannot expose Rust test-crate
internals as a library API.

`vendor/rig/crates/rig-core/src/wasm_compat.rs::Elapsed` is likewise a
Rust/WASM scheduling helper. Crystal's runtime already supplies elapsed-time
measurement uniformly and does not expose a separate target-dependent wrapper;
the three compatibility marker modules are ported in
`src/crig/wasm_compat.cr`.
