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
require "./serve/writer_stream"
require "./serve/writer"
require "./serve/recorder"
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
  # erasure, the layer vocabulary, and the adapters that make a model, a tool, a
  # memory or an index a handler.
  #
  # **What this port ships, and what it does not** (`plans/v43.md`, Phase 12's
  # dated *Packaging decisions*). A dispatch here is a direct call — `Serve#serve`
  # on the handler a host holds, or `Serve.serve_inline` when there is no bus at
  # all — because there is no scheduler to hand a future to. Upstream's bus
  # (`rig-agent`) and ECS driver (`rig-ecs`) are not the parity target. Still
  # owed by this phase: the completion writer (`Reply.written`, a fiber over an
  # unbuffered channel) and the `Recorder` interface beside `Origin`.
  module Serve
  end
end
