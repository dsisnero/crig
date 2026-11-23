# Next upstream target

Work that is **not** v0.44.0 parity. Nothing here is portable from the pinned
tree: the plan's first draft was written against a newer `rig-core` than
`vendor/rig` (at the time v0.43.0, now v0.44.0,
`2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`), and these items name symbols that
release does not have. Start here after re-pinning.

**Re-checked against v0.44.0 (2026-11-23):** still not in the pin. The grep above
returns nothing at `2d1071e0` too, and v0.44.0's own client work is different —
#2691's consistent provider client constructors and the `client/verify.rs` →
`operation/verify.rs` move, both of which belong to
[`plans/v44.md`](./v44.md) Phase 3. The collapse below therefore stays post-v0.44
work, not a v0.44.0 port gap.


- [ ] Collapse the client machinery to `Provider` + `Has*` capability traits and
  delete the alias tree (upstream #2441, #2440).
- [ ] Default provider types to the erased transport and reproduce
  `BoxedHttpClient` behavior without a Crystal type-erasure equivalent
  (upstream #2401, #2397).
  Evidence for both: `grep -rn 'trait Provider\|trait Has[A-Z]\|BoxedHttpClient'
  vendor/rig/crates/rig-core/src/` returns nothing, and the pin's erased
  transport is `http_client::DynHttpClient` (ported as `Driver::HttpTransport`
  around `Crig::HttpClient::Native`, ledger `src/driver.rs` rows). The port's
  pre-0.43 ergonomics (`Crig::Client::{CompletionClient,EmbeddingsClient,
  ModelListingClient,VerifyClient,AnyClient,DynClientBuilder}`, the
  `Provider`/`ProviderBuilder`/`ProviderClient` aliases) are extra surface with
  no `rig-core` counterpart either way: they are neither required nor forbidden
  by this release, and retiring them belongs with the collapse the next target
  asks for.
