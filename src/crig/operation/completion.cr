require "../wire/operation"
require "../wire/call"
require "../completion"
require "../streaming/event"
require "./finish"
require "./turn"

module Crig
  module Operation
    # Generating an assistant turn, unary or streamed (upstream
    # `operation::Completion`, #2538): its request is a completion request,
    # its events are the stream vocabulary, its end is the provider's
    # `Finish`, and its response is the folded completion response.
    #
    # The call's span (upstream `Operation::fold` builds one from the
    # request's model) is owed by Phase 6's `Traced` fold — registered in
    # `plans/v43.md` Phase 6's "Deferred into this phase" list; the fold takes
    # the wire's provider name only.
    class Completion < Crig::Wire::Operation
      alias Request = Crig::Completion::Request::CompletionRequest
      alias Event = Crig::Streaming::StreamEvent
      alias End = Finish
      alias Response = Crig::Completion::CompletionResponse(JSON::Any)
      alias Fold = Turn

      # The fold of a reply from the wire's provider.
      def fold(_request : Request, call : Crig::Wire::Call) : Fold
        Fold.new(call.wire.name)
      end
    end
  end
end
