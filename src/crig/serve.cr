require "./serve/serving_policy"
require "./serve/dispatch"
require "./serve/folded"
require "./serve/stream_tap"
require "./serve/refused_stream"
require "./serve/reply"
require "./serve/observe"
require "./serve/observed"
require "./serve/observed_stream"
require "./serve/serve"
require "./serve/handler"
require "./serve/erased_handler"

module Crig
  # Handler serving (upstream `serve`, #2538): the driver's queue and ordering
  # policy as data, the context for one dispatch, the reply a handler answers
  # with, the observer a run records through, and the handler interface with its
  # erasure.
  #
  # What is still Phase 12's: the adapters that wrap a model, tool, memory or
  # index in a handler, the layer vocabulary, and the bus that dispatches.
  module Serve
  end
end
