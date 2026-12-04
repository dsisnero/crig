require "../wire/operation"
require "../wire/call"
require "../completion"
require "../streaming/event"
require "../telemetry/span_builder"
require "./finish"
require "./turn"

module Crig
  module Operation
    # Generating an assistant turn, unary or streamed (upstream
    # `operation::Completion`, #2538): its request is a completion request,
    # its events are the stream vocabulary, its end is the provider's
    # `Finish`, and its response is the folded completion response.
    #
    class Completion < Crig::Wire::Operation
      alias Request = Crig::Completion::Request::CompletionRequest
      alias Event = Crig::Streaming::StreamEvent
      alias End = Finish
      alias Response = Crig::Completion::CompletionResponse(JSON::Any)
      alias Fold = Turn

      # The fold of a reply from the wire's provider, under the call's
      # canonical completion span (named by the request's model override, else
      # the wire's, and by the endpoint's own operation when it has one). Its
      # system instructions are recorded only when the request opted in.
      def fold(request : Request, call : Crig::Wire::Call) : Fold
        telemetry = call.wire.telemetry.try(&.call(call.mode)) || default_telemetry(call.mode)
        target = call.wire.replay
        target = target.route(request) || target if target
        model = request.model || call.wire.model || target.try(&.model) || ""
        span = Crig::Telemetry::SpanBuilder.new(call.wire.name, model, telemetry)
          .system_instructions(request.system_instructions, request.record_telemetry_content)
          .build
        call.instrument(span)
        api = target.try(&.api) || Crig::Completion::Api.new(call.wire.api || call.wire.name)
        origin = Crig::Completion::Origin.new(api, call.wire.name, model)
        if target && target.binds_context?(model)
          origin.context = Crig::Completion::History.context_of(request, target, model)
        end
        Fold.new(origin, span, wire: target.try(&.states_finish_reason?) || false, accept_unknown_finish: request.accept_unknown_finish_reasons?, call_id_slot: target.try(&.call_id_slot))
      end

      # A prepared value is the request both encoding and folding must use.
      def prepare(request : Request, descriptor : Crig::Wire::Descriptor) : Request
        target = descriptor.replay || raise Crig::ProviderError.request("completion wire `#{descriptor.name}` names no replay target")
        request.validate_message_content
        model = request.model.presence || target.model.presence
        request = Crig::Completion::Preparation.resolve(request, model)
        target = target.route(request) || target
        Crig::Completion::Options::Merge.check(target, request)
        request = Crig::Completion::Preparation.overlay(request, target)
        request = request.replayable_to(target)
        request.validate_message_content
        request
      end

      # Legacy wires still name their mapper rather than a replay target.
      # Their retirement and the descriptor-only driver door are owned by P6
      # provider adoption (plans/v44.md); native targets use the contract above.
      def prepare(request : Request, wire) : Request
        descriptor = wire.describe
        return prepare(request, descriptor) if descriptor.replay
        if wire.is_a?(Crig::Completion::Options::Mapper)
          Crig::Completion::Options::Merge.check(wire, request)
        end
        request
      end

      # Fold one `delta` into an item, the way a streamed block's fields grow
      # (upstream `operation::completion::merge`): a string appends to a string,
      # an array extends an array, any other value replaces its field, and the
      # delta's own `type` is not a field of the item. An item that is no object
      # becomes one.
      def self.merge(item : JSON::Any, delta : Hash(String, JSON::Any)) : JSON::Any
        fields = item.as_h?.try(&.dup) || {} of String => JSON::Any
        delta.each do |key, value|
          next if key == "type"

          current = fields[key]?
          if current && (text = current.as_s?) && (fragment = value.as_s?)
            fields[key] = JSON::Any.new(text + fragment)
          elsif current && (list = current.as_a?) && (more = value.as_a?)
            fields[key] = JSON::Any.new(list + more)
          else
            fields[key] = value
          end
        end
        JSON::Any.new(fields)
      end

      # Canonical model replies enter the same fold before runtime history.
      def self.relayed_response(choice : Array(Crig::Completion::AssistantContent), response_id : String? = nil) : Response
        turn = Turn.relayed("unknown")
        items = Turn::Items.new
        choice.each { |content| turn.write_content(items, content) }
        items.each { |item| turn.absorb(item.event || raise "expected event") }
        turn.finish(Finish.new(response_id: response_id), Crig::Wire::Reply.new(provider: "unknown"))
      end

      # A completion re-emitted as the events a stream would have carried
      # (upstream's crate-private `operation::completion::events_of`, #2538): one
      # writer pass over the reply's parts, in the order they were assembled, so
      # a recorded response can be replayed as the stream it came from.
      #
      # A whole part closes as it is written, so nothing is left open here. The
      # one way upstream's `events_of` can fail — tool-call arguments that do not
      # parse — is unreachable in the port, whose `ToolCall` holds parsed JSON.
      def self.events_of(response : Crig::Completion::CompletionResponse(JSON::Any)) : Turn::Items
        items = Turn::Items.new
        turn = Turn.new(response.provider)
        response.choice.each { |content| turn.write_content(items, content) }
        items
      end

      # A completion in each mode: `chat` for a unary reply, `chat_streaming`
      # for a streamed one.
      private def default_telemetry(mode : Crig::Wire::Mode) : Crig::Telemetry::GenAiOperation
        mode.streaming? ? Crig::Telemetry::GenAiOperation::ChatStreaming : Crig::Telemetry::GenAiOperation::Chat
      end
    end
  end
end
