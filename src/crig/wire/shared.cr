require "json"
require "deque"
require "../streaming/event"

module Crig
  module Wire
    # One reply's items and end, shared by the writer that fills them and the
    # stream that takes them (upstream `wire::reply::Shared`, #2538).
    #
    # `Op` is the operation, `E` its event type, `EndT` its end, and `F` its
    # fold. Crystal cannot derive `Op`'s associate types in an instance
    # variable, so they are threaded as type parameters.
    class Shared(Op, E, EndT, F)
      # The fold that absorbs the reply's events.
      getter fold : F
      # The items the decoder wrote, in order.
      getter items : Deque(Streaming::Item(E))
      # The provider's end, once the reply ended.
      property end_value : EndT?
      # The reply's provider document (a completion's `raw`), when the decoder
      # recorded one.
      property raw : JSON::Any?
      # The provider's transport request id from the reply headers.
      property request_id : String?
      # The whole reply body as one document, when the transport reported it.
      property document : JSON::Any?
      # The concrete request path.
      property route : String

      def initialize(
        @fold : F,
        @request_id : String? = nil,
        @document : JSON::Any? = nil,
        @route : String = "",
      )
        @items = Deque(Streaming::Item(E)).new
        @end_value = nil
        @raw = nil
      end
    end
  end
end
