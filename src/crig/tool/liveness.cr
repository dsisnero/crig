module Crig
  module Tool
    # Whether a tool's owner still serves it (upstream `LivenessFn`): the probe a
    # refreshable source answers with, so a listing can drop a tool that has gone
    # away without a call failing. Inline execution never consults it.
    #
    # Upstream holds `Arc<dyn Fn() -> bool>`; a Crystal `Proc` is already a
    # reference, so the alias is the call itself.
    alias LivenessFn = Proc(Bool)
  end
end
