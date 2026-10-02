# Rust telemetry runtime divergence

Upstream's completion-parent contract lives in
`vendor/rig/crates/rig-core/src/telemetry/mod.rs`. Its
`completion_parent_span!` macro and `CompletionSpanBuilder` depend on Rust
`tracing` callsite identifiers and compile-time static field declarations:
those fields determine whether a current runtime span can be reused.

Crystal emits the same GenAI provider, model, response, usage, and optional
content fields through `src/crig/telemetry.cr`. It also preserves the pure
completion-parent field-set classifier used by the interoperability contract.
Crystal's `tracing` runtime does not expose Rust macro callsite identities or
the compile-time span-field declaration mechanism, so it cannot reproduce
Rust's parent-span adoption/warn-once internals without inventing a
non-portable public macro system.

This is an intentional runtime-level divergence only. Observable provider
completion behavior, request/response telemetry attributes, and opt-in
content recording remain covered by `spec/crig/telemetry_spec.cr`.
