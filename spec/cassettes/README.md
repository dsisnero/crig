# The port's own cassette copies

The replay harness normally reads the pinned corpus in `vendor/rig`
(`crates/rig-cassette/fixtures/cassettes`) in place — the provider recordings are
upstream's, and the port does not ship them. This directory holds the
**exceptions**: recordings a cell still needs after the pinned release stopped
carrying them.

`Crig::Cassette` resolves a cassette name against this directory first and falls
back to the vendor corpus, so a copy here wins for the name it carries and
everything else keeps reading the vendor tree. A matrix directory is resolved the
same way.

## What is here and why

| Directory | Cells | Origin |
| --- | --- | --- |
| `openai/truncated_turn_matrix` | `spec/crig/cassette/truncated_turn_matrix_spec.cr` (17 of its 18 cells) | `vendor/rig` at `v0.43.0` (`654567eb64274fca00cab86cdd32c86b9913769e`), `crates/rig-cassette/fixtures/cassettes/openai/truncated_turn_matrix` |

The v0.44.0 pin (`2d1071e0e0c602f994e9d6cfd8cf5faea6f53650`) deleted that matrix
when upstream reshaped its cassette corpus ("shape-matched cassettes, encoder
snapshots, and a coverage gate", #2720): 85 `openai/` cassette directories became
66, and `truncated_turn_matrix` was not among the survivors. The cells it backs
(the truncation reason, the partial text, the usage that survives an empty turn,
and the parity between the blocking and streamed transports) are behaviors the
port still pins, so the recordings moved here rather than the cells being
deleted with the pin.

## Adding a copy

Add it only when the pinned corpus no longer has a recording a cell still needs,
and record the row above with the upstream release and commit it came from. Do not
copy a recording that the pin still carries: the vendor tree is the corpus, and a
duplicate drifts from it silently. `spec/crig/cassette/replay_spec.cr` pins the
resolution order (local copy first, vendor second, `CRIG_CASSETTE_ROOT` and
`Crig::Cassette.cassettes_dir=` over both).
