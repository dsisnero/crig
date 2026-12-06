require "json"
require "./messages_event"
require "./messages_counts"
require "./messages_citations"
require "../../internal/wire"
require "../../../wire/decoder"
require "../../../wire/out"
require "../../../operation/completion"
require "../models"

module Crig::Providers::Anthropic::Wire
  alias Writer = Crig::Wire::Out(Crig::Operation::Completion, Crig::Streaming::StreamEvent, Crig::Operation::Finish, Crig::Operation::Turn)

  # One indexed native state machine for whole and streamed Messages replies.
  class MessagesDecoder < Crig::Wire::Decoder(Crig::Operation::Completion, MessagesEvent, Crig::HttpClient::WireFrame, Writer)
    alias N = MessagesFields
    alias Block = Crig::Operation::Block
    KNOWN_EVENT_TYPES = %w[message message_start content_block_start content_block_delta content_block_stop message_delta message_stop ping error]

    @open = {} of UInt64 => {String, String}
    @started = Set(UInt64).new
    @opened = false
    @start = MessagesCounts.new
    @response_id : String? = nil
    @response_model : String? = nil
    @container : JSON::Any? = nil

    def initialize(@unsigned_thinking : Bool = false)
    end

    def classify(frame : Crig::HttpClient::WireFrame) : Crig::Wire::WireEvent(MessagesEvent)
      data = frame.as_str
      Crig::Providers::Internal::Wire.classify_tagged_frame(data, "type", ->(tag : String) { KNOWN_EVENT_TYPES.includes?(tag) }) do |raw|
        fields = Crig::JSONUtils.parse_full_width(raw)
        MessagesEvent.new(fields, N.str(fields, "type") == "error" ? data : nil)
      end
    end

    def decode(event : MessagesEvent, writer : Writer) : Crig::Wire::Flow
      fields = event.fields
      case event.kind
      when "message" then return whole(fields, writer)
      when "message_start"
        if message = N.value(fields, "message").try(&.as_h?)
          metadata(JSON::Any.new(message))
        end
      when "content_block_start" then start(event.index, event.item("content_block"), writer)
      when "content_block_delta" then delta(event.index, event.item("delta"), writer)
      when "content_block_stop"  then stop(event.index, writer)
      when "message_delta"
        delta = N.value(fields, "delta")
        note_container(N.value(delta, "container"))
        reason = N.str(delta, "stop_reason") || return Crig::Wire::Flow::More
        return end_reply(@start.terminal(N.value(fields, "usage")), reason, N.value(delta, "stop_details"), writer)
      when "error" then raise Crig::ProviderError.from_provider_body(event.raw || "")
      end
      Crig::Wire::Flow::More
    end

    private def metadata(message : JSON::Any) : Nil
      @start = MessagesCounts.new(N.value(message, "usage"))
      @response_id = N.str(message, "id")
      @response_model = N.str(message, "model")
      note_container(N.value(message, "container"))
    end

    private def note_container(container : JSON::Any?) : Nil
      @container = container if container && !container.raw.nil?
    end

    private def whole(message : JSON::Any, writer : Writer) : Crig::Wire::Flow
      metadata(message)
      N.array(message, "content").each_with_index do |block, index|
        unless N.str(block, "type")
          raise Crig::ProviderError.response("Anthropic content block #{index} has no string `type`")
        end
        start(index.to_u64, block, writer)
        stop(index.to_u64, writer)
      end
      end_reply(@start, N.str(message, "stop_reason"), N.value(message, "stop_details"), writer)
    end

    private def end_reply(counts : MessagesCounts, reason : String?, details : JSON::Any?, writer : Writer) : Crig::Wire::Flow
      @open.keys.sort!.each do |index|
        kind, json = @open[index]
        next if kind == "tool_use" && !json.empty? && !object_input?(json)
        stop(index, writer)
      end
      if container = @container
        item = JSON::Any.new({"type" => JSON::Any.new("container"), "container" => container})
        writer.whole(writer.fresh_index, Block.opaque(true), item, "")
      end
      finish, error = finish_of(reason, details)
      writer.end(Crig::Operation::Finish.new(usage: counts.usage, reason: finish, response_id: @response_id, model: @response_model, error: error))
    end

    private def object_input?(json : String) : Bool
      !Crig::JSONUtils.parse_tool_arguments(json).as_h?.nil?
    rescue JSON::ParseException
      false
    end

    private def finish_of(reason : String?, details : JSON::Any?) : {Crig::Completion::FinishReason?, String?}
      kind = case reason
             when nil                                           then return {nil, nil}
             when "end_turn", "stop_sequence", "pause_turn"     then "stop"
             when "max_tokens", "model_context_window_exceeded" then "length"
             when "tool_use"                                    then "tool_calls"
             when "refusal"
               explanation = N.str(details, "explanation")
               error = explanation && !explanation.empty? ? explanation : "The model refused to complete the request"
               return {Crig::Completion::FinishReason.from_wire("content_filter"), error}
             else return {Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Other, reason), nil}
             end
      {Crig::Completion::FinishReason.from_wire(kind), nil}
    end
  end
end

require "./messages_decoder/blocks"
