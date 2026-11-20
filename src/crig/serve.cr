require "./serve/serving_policy"
require "./serve/dispatch"
require "./serve/folded"
require "./serve/stream_tap"
require "./serve/reply"

module Crig
  # Handler serving (upstream `serve`, #2538): the driver's queue and ordering
  # policy as data, the context for one dispatch, and the reply a handler
  # answers with. The `Serve`/`ErasedHandler` runtime that dispatches through
  # them is Phase 12's remaining work, so this module still holds no dispatch.
  module Serve
  end
end
