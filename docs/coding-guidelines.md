# Coding Guidelines

Preserve upstream behavior first. Keep naming drift explicit in the parity
inventory, use exact numeric widths when semantics depend on them, and avoid
replacing upstream behavior with more idiomatic Crystal behavior unless the
deviation is documented.

## Divergence Bar

A divergence is justified only by **(a) Crystal cannot express the upstream
behavior** (no equivalent primitive; the runtime forbids it) or **(b) Crystal
does it better** without changing observable behavior. Convenience,
pre-existing legacy shapes and "we will align later" are not justifications.

When upstream removes a type or behavior, the port removes it too (see the
`CompletionError` retirement): keeping extra public surface as a "window",
"compatibility shim" or "sugar" is a divergence, not a neutral extra.

When the faithful behavior is genuinely blocked, it does not become a
divergence — it becomes a work item in the target phase's **Deferred into this
phase** list in `plans/v43.md`, recording the upstream reference, the file that
stands in for it today, and the spec that must stay green. A source comment
alone is not enough.

## File Organization

Follow Ruby/Crystal file naming conventions: one class/struct/enum per file,
with a snake_case filename matching the primary type (e.g.
`class CompletionRequest` lives in `completion_request.cr`). Do not add new
top-level types to a file that already defines multiple types, and prefer
splitting existing monolith files (keeping tests green after each move) over
appending to them. Specs mirror source paths one level deep:
`src/crig/foo/bar.cr` -> `spec/crig/foo/bar_spec.cr`.
