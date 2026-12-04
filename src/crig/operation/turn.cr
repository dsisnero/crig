require "json"
require "tracing"
require "deque"
require "../wire/fold"
require "../wire/reply"
require "../streaming/event"
require "../json_utils"
require "./arguments"
require "./call_fragment"
require "./finish"
require "./priced"
require "./malformed_tool_input"

module Crig
  module Operation
    # The completion fold (upstream `operation::completion::Turn`, #2538): it
    # is both sides of one reply — the writer state a decoder fills in (open
    # parts, what they accumulated, the issuer of the reply's reasoning) and
    # the parts the consumer has taken, in the position they started.
    #
    # A decoder writes through the writer methods here, each of which emits
    # the part's events; the stream hands every event back to `absorb`, so the
    # fold builds the response the consumer saw.
    class Turn
      include Crig::Wire::Fold

      # The items a writer publishes into.
      alias Items = Deque(Crig::Streaming::Item(Crig::Streaming::StreamEvent))

      # The provider the reply is from, and the default issuer of its
      # reasoning.
      getter provider : String
      getter origin : Crig::Completion::Origin
      @wire : Bool
      @accept_unknown_finish : Bool

      @next_part : Int32
      @choice : Array(Crig::Completion::AssistantContent?)
      @open_text : Hash(Int32, String)
      @open_reasoning = Set(Int32).new

      # The fold of a stream relayed from another fold, which built its
      # events: it only collects them (upstream `Turn::relayed`, #2538).
      def self.relayed(provider : String) : self
        new(provider)
      end

      # Who the reply is from, as the relay or the writer's owner states it.
      # A relayed fold starts under its label and takes the origin the relay
      # sends before its first item.
      def origin=(origin : Crig::Completion::Origin) : Nil
        @origin = origin
      end

      # The model the request named, which is what the catalog prices. A request
      # that names none is priced at the model the provider reports.
      @model : String

      def initialize(@provider : String, @span : Tracing::Span? = nil, @model : String = "")
        @origin = Crig::Completion::Origin.new(@provider, @provider, @model)
        @wire = false
        @accept_unknown_finish = false
        @next_part = 0
        @choice = [] of Crig::Completion::AssistantContent?
        @open_text = {} of Int32 => String
      end

      def initialize(origin : Crig::Completion::Origin, span : Tracing::Span? = nil, *, wire : Bool = false, accept_unknown_finish : Bool = false, call_id_slot : String? = nil)
        initialize(origin.provider, span, origin.model)
        @origin = origin
        @wire = wire
        @call_id_slot = call_id_slot
        @accept_unknown_finish = accept_unknown_finish
      end

      # The parts taken so far, in their position; a part that has not ended
      # is not among them.
      def snapshot : Array(Crig::Completion::AssistantContent)
        indexed_ordered(@choice.each_with_index.compact_map { |content, position| content ? {position, content} : nil }.to_a, @indexed_first_incomplete)
      end

      # Writer: close every part still open, in the order it opened. A call
      # closes when its arguments parse; one whose input never completed is
      # dropped.
      # One run still open when the reply ends is its last part, so it
      # completes; every other open item was cut short.
      def close_open(items : Items) : Nil
        finish_items(items, false)
      end

      # Fold: close every part the writer left open when the reply ends.
      def close(items : Items) : Nil
        finish_items(items, false)
        close_open(items)
      end

      # Fold: one event the consumer is about to see.
      def absorb(event : Crig::Streaming::StreamEvent) : Nil
        index = event.part.index
        case event.event
        in .start?
          grow_choice(index)
        in .text?
          @open_text[index] = (@open_text[index]? || "") + (event.text || "")
        in .reasoning?
          @open_reasoning << index
          @open_text[index] = (@open_text[index]? || "") + (event.text || "")
        in .arguments?
        in .end?
          grow_choice(index)
          if content = event.content
            @choice[index] = content
          end
          @open_text.delete(index)
          @open_reasoning.delete(index)
        end
      end

      # Fold: the response, from every part that ended, the text the consumer
      # already took of a text part still open, and the provider's end when it
      # arrived.
      def partial(end_value : Finish?, reply : Crig::Wire::Reply, failure : Exception? = nil) : Crig::Completion::CompletionResponse(JSON::Any)
        parts = @choice.each_with_index.compact_map do |part, index|
          content = part || @open_text[index]?.try { |text| partial_text(index, text) }
          content ? {index, content} : nil
        end
        unfinished = end_value.nil? || !@indexed_open.empty? || @choice.any?(Nil) || @choice.size < @next_part
        choice = indexed_ordered(parts.to_a, unfinished ? 0 : @indexed_first_incomplete)
        partial = response(choice, end_value || Finish.new, reply)
        unless end_value
          if failure
            partial.error ||= failure.message || failure.to_s
          else
            partial.aborted = "the caller stopped reading before the provider ended the reply"
          end
        end
        partial
      end

      # Fold: the response, from the parts absorbed and the provider's end.
      def finish(end_value : Finish, reply : Crig::Wire::Reply) : Crig::Completion::CompletionResponse(JSON::Any)
        response = response(snapshot, end_value, reply)
        @span.try do |span|
          span.record_response(
            response.response_id,
            response.model,
            response.usage,
          )
        end
        response
      end

      private def response(
        choice : Array(Crig::Completion::AssistantContent),
        end_value : Finish,
        reply : Crig::Wire::Reply,
      ) : Crig::Completion::CompletionResponse(JSON::Any)
        # The requested model prices the counters; a request that named none is
        # priced at the model the provider reports (upstream's `origin.model`
        # fallback).
        model = @model
        model = end_value.model || "" if model.empty?
        # Legacy bus writers name their provider only when they finish.
        # Their origin-taking writer door is registered in Phase 7.
        provider = @origin.provider.presence || reply.provider
        api = @origin.api.as_str.presence || reply.api || provider
        origin = Crig::Completion::Origin.new(api, provider, model)
        origin.context = @origin.context
        origin.response_model = end_value.model.presence
        origin.response_id = end_value.response_id.presence
        error = end_value.error
        error ||= "the provider ended the reply without a finish reason" if @wire && end_value.reason.nil?
        if @wire && @indexed_unfinished_call && !end_value.reason.try(&.kind.length?)
          error ||= "the provider ended the reply with a tool call it never finished"
        end
        Crig::Completion::CompletionResponse(JSON::Any).new(
          choice,
          Priced.usage(end_value.usage, provider, model),
          reply.raw,
          response_id: end_value.response_id,
          model: end_value.model,
          finish_reason: end_value.reason,
          provider_request_id: reply.provider_request_id,
          provider: reply.provider,
          api: reply.api,
          origin: origin,
          error: error,
          accepts_unknown_finish_reasons: @accept_unknown_finish,
        )
      end

      # The text a part that has not ended took so far.
      private def partial_text(index : Int32, text : String) : Crig::Completion::AssistantContent
        return Crig::Completion::AssistantContent.text(text) unless @open_reasoning.includes?(index)
        Crig::Completion::AssistantContent.reasoning(text)
      end

      private def grow_choice(index : Int32) : Nil
        return if @choice.size > index

        (index + 1 - @choice.size).times { @choice << nil }
      end

      private def next_part : Crig::Streaming::Part
        part = Crig::Streaming::Part.of(@next_part)
        @next_part += 1
        part
      end

      private def emit(items : Items, event : Crig::Streaming::StreamEvent) : Nil
        items << Crig::Streaming::Item(Crig::Streaming::StreamEvent).event(event)
      end
    end
  end
end

require "./turn/indexed"

require "./turn/indexed_citations"
