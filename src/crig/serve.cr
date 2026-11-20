require "./serve/serving_policy"
require "./serve/dispatch"
require "./serve/folded"
require "./serve/stream_tap"
require "./serve/refused_stream"
require "./serve/answer"
require "./serve/resolver"
require "./serve/reply"
require "./serve/observe"
require "./serve/observed"
require "./serve/observed_stream"
require "./serve/serve"
require "./serve/handler"
require "./serve/erased_handler"
require "./serve/decision"
require "./serve/verdict"
require "./serve/intercept"
require "./serve/layer_stream"
require "./serve/layer"
require "./serve/tool_adapter"
require "./serve/tool_fn"
require "./serve/memory_adapter"
require "./serve/retrieve_adapter"
require "./serve/adapters"

module Crig
  # Handler serving (upstream `serve`, #2538): the driver's queue and ordering
  # policy as data, the context for one dispatch, the reply a handler answers
  # with, the observer a run records through, the handler interface with its
  # erasure, and the adapters that make a model a handler.
  #
  # What is still Phase 12's: the tool, memory and retrieve adapters, the layer
  # vocabulary, and the bus that dispatches.
  module Serve
  end
end
