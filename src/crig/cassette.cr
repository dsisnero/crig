# Recording and replay for the port's effects (upstream `rig-cassette`'s
# `effect_log` half): a durable effect log with its checkpoint envelope, a
# recorder that folds every served dispatch into one, and a replayer that
# answers from one with the pin's divergence rules.
#
# What this crate's other halves are here, and why:
#
# - the **HTTP half** (provider record/replay, scrubbing, cassettes) is the
#   port's own spec harness under `spec/support/cassette.cr` with its corpus at
#   `spec/cassettes/`: it exists to exercise decoders on the bytes a provider
#   sent, which no library caller reaches;
# - the **agent and ECS integrations** encode runtimes this port does not have
#   (`plans/v44.md` Phase 15, 15B), so their replay split is not ported either.
#
# The upstream acceptance group `TYPED_OPTIONS` §13 is this crate's
# specification as far as the port is concerned: its cells are the typed
# provider work Phases 2–6 satisfied, not the log's.
require "./cassette/effect_log"
