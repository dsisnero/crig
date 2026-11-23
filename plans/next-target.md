# Next upstream target

Work that is **not** v0.43.0 parity. Nothing here is portable from the pinned
tree: the plan's first draft was written against a newer `rig-core` than
`vendor/rig` (v0.43.0, `654567eb64274fca00cab86cdd32c86b9913769e`), and these
items name symbols that release does not have. Start here after re-pinning.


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
