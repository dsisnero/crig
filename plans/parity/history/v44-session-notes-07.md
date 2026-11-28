# v0.44 session notes — part 7

**Status: archived snapshot (2026-11-28).** Historical figures and next steps
are preserved as recorded; resume only from [the live roadmap](../../parity.md).

- **Phase 4's extensions compose, so the order is not free.** Anthropic's
  `MessagesStop` blocks Z.AI's and Minimax's Messages routes (both are landed and
  read it), and OpenAI's `options.rs` (the mapping half of its wire) goes with
  OpenAI's provider phase. Both are registered in `plans/v44.md`'s measured order.
  Groq's, llama.cpp's and OpenAI's extensions are the template: `extension.cr` (a
  path the guard exempts), cells through the provider's own wire, one line in
  `EXTENSION_WALK` and one in the walk's macro list — with
  `spec/support/provider_extensions.cr` supplying the
  body/recorded-reply/reserved-leaf harness.
- **The 937 `missing` rows are the drain, not a verdict.** Most are discovery
  renames — v0.44 turned free functions into inherent methods, split modules and
  reorganized the test suites — so each phase starts by re-pointing rows at the
  cell that already carries the behavior. The ceiling in
  `spec/crig/ledger_triage_spec.cr` (937) only falls, lowered in the same
  commit that drains rows.
- **Do not "fix" a red gate by widening a ratchet**, bulk-marking rows, or
  appending to the ledger across versions. `plans/parity.md`'s *Re-pinning
  upstream* section records what each of those cost.
