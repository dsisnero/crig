require "./chat_fields"
require "./chat_event"
require "./chat_citations"

module Crig::Providers::Cohere::Wire
  alias Writer = Crig::Wire::Out(Crig::Operation::Completion, Crig::Streaming::StreamEvent, Crig::Operation::Finish, Crig::Operation::Turn)

  # Indexed native decoder for unary replies and SSE events (pinned streaming.rs).
  class ChatDecoder < Crig::Wire::Decoder(Crig::Operation::Completion, ChatEvent, Crig::HttpClient::WireFrame, Writer)
    CALLS = 1_u64 << 20
    PLAN  = 1_u64 << 21
    TAGS  = %w[message-start content-start content-delta content-end tool-plan-delta tool-call-start tool-call-delta tool-call-end citation-start citation-end message-end debug]
    alias N = Crig::JSONUtils::Lenient
    alias B = Crig::Operation::Block
    @open = {} of UInt64 => {Symbol, String}
    @started = {} of UInt64 => Symbol
    @response_id : String?

    def self.checked(index : UInt64) : UInt64
      raise Crig::ProviderError.response("Cohere stated index #{index}, past the #{CALLS} parts or calls a reply may hold") if index >= CALLS
      index
    end

    def classify(frame : Crig::HttpClient::WireFrame) : Crig::Wire::WireEvent(ChatEvent)
      text = frame.as_str
      first = ->(data : String) do
        Crig::Providers::Internal::Wire.classify_tagged_frame(data, "type", ->(tag : String) { TAGS.includes?(tag) }) do |json|
          fields = Crig::JSONUtils.parse_full_width(json)
          raise JSON::ParseException.new("Cohere event names no type", 0, 0) unless N.str(fields, "type")
          ChatEvent.new(fields)
        end
      end
      fallback = ->(data : String) do
        Crig::Providers::Internal::Wire.classify_marker_keyed_frame(data, ["message"]) { |json| ChatEvent.new(Crig::JSONUtils.parse_full_width(json)) }
      end
      Crig::Providers::Internal::Wire.classify_or_untagged(text, "type", first, fallback)
    end

    def decode(event : ChatEvent, writer : Writer) : Crig::Wire::Flow
      case event.kind
      when ""                                                                       then return whole(event.document, writer)
      when "message-start"                                                          then @response_id = N.str(event.document, "id")
      when "content-start", "content-delta", "content-end"                          then content_event(event, writer)
      when "tool-plan-delta", "tool-call-start", "tool-call-delta", "tool-call-end" then tool_event(event, writer)
      when "citation-start"                                                         then cite(event.message("citations"), writer)
      when "message-end"
        delta = event.document["delta"]?
        return end_reply(delta.try(&.["usage"]?), N.str(delta, "finish_reason"), N.str(delta, "error"), writer)
      end
      Crig::Wire::Flow::More
    end

    private def content_event(event : ChatEvent, writer : Writer) : Nil
      case event.kind
      when "content-start" then content(event.index, event.message("content"), writer)
      when "content-delta" then grow(event.index, event.message("content"), writer)
      when "content-end"   then stop(event.index, writer)
      end
    end

    private def tool_event(event : ChatEvent, writer : Writer) : Nil
      case event.kind
      when "tool-plan-delta"
        if text = event.document.dig?("delta", "message", "tool_plan").try(&.as_s?)
          plan(text, writer)
        end
      when "tool-call-start" then call(event.index, event.message("tool_calls"), writer)
      when "tool-call-delta"
        arguments(CALLS + event.index, event.message("tool_calls").dig?("function", "arguments").try(&.as_s?) || "", writer)
      when "tool-call-end" then stop(CALLS + event.index, writer)
      end
    end

    private def content(index : UInt64, part : JSON::Any, writer : Writer) : Nil
      self.class.checked(index)
      kind, block, key = case N.str(part, "type")
                         when "text", nil then {:text, B.text, "text"}
                         when "thinking"  then {:thinking, B.reasoning, "thinking"}
                         else                  {:opaque, B.opaque(true), ""}
                         end
      @open[index] = {kind, ""}
      @started[index] = kind
      writer.open(index, block, part)
      writer.push(index, N.str(part, key) || "")
    end

    private def grow(index : UInt64, delta : JSON::Any, writer : Writer) : Nil
      kind, _ = @open[index]? || raise Crig::ProviderError.response("Cohere streamed content to part #{index}, which is not open")
      if kind == :opaque
        writer.edit(index) { |item| Crig::Operation::Completion.merge(item, delta.as_h? || {} of String => JSON::Any) }
        return
      end
      key = kind == :thinking ? "thinking" : kind == :plan ? "tool_plan" : "text"
      text = N.str(delta, key) || return
      writer.push(index, text)
      writer.edit(index) { |item| Crig::Operation::Completion.merge(item, {key => JSON::Any.new(text)}) }
    end

    private def plan(text : String, writer : Writer) : Nil
      unless @started.has_key?(PLAN)
        @open[PLAN] = {:plan, ""}
        @started[PLAN] = :plan
        writer.open(PLAN, B.reasoning, JSON::Any.new({"type" => JSON::Any.new("tool_plan"), "tool_plan" => JSON::Any.new("")}))
      end
      grow(PLAN, JSON::Any.new({"tool_plan" => JSON::Any.new(text)}), writer)
    end

    private def call(index : UInt64, item : JSON::Any, writer : Writer) : Nil
      stop(PLAN, writer) if @open.has_key?(PLAN)
      index = CALLS + self.class.checked(index)
      @open[index] = {:call, ""}
      @started[index] = :call
      id = N.str(item, "id") || ""
      name = item.dig?("function", "name").try(&.as_s?) || ""
      if name.empty?
        writer.fragment(index, Crig::Operation::CallFragment.new(id: id))
      else
        writer.open(index, B.call(Crig::Completion::CallId.from_wire(id), name), item)
      end
      arguments(index, item.dig?("function", "arguments").try(&.as_s?) || "", writer)
    end

    private def arguments(index : UInt64, text : String, writer : Writer) : Nil
      kind, held = @open[index]? || raise Crig::ProviderError.response("Cohere streamed arguments to call #{index - CALLS}, which is not open")
      raise Crig::ProviderError.response("Cohere streamed arguments to a non-call") unless kind == :call
      @open[index] = {kind, held + text}
      writer.push(index, text)
    end

    private def stop(index : UInt64, writer : Writer) : Nil
      kind, text = @open.delete(index) || raise Crig::ProviderError.response("Cohere ended block #{index}, which is not open")
      writer.edit(index) do |item|
        kept = if kind == :text
                 !(N.str(item, "text") || "").strip.empty?
               elsif kind == :call
                 args = text.strip.empty? ? "{}" : text
                 item.dig?("function").try(&.as_h?).try { |function| function["arguments"] = JSON::Any.new(args) }
                 object?(args)
               else
                 true
               end
        kept ? item : JSON::Any.new(nil)
      end
      writer.finish(index)
    end

    private def end_reply(usage : JSON::Any?, reason : String?, error : String?, writer : Writer) : Crig::Wire::Flow
      @open.keys.sort!.each do |index|
        kind, text = @open[index]
        if kind != :call || text.strip.empty? || object?(text)
          stop(index, writer)
        end
      end
      error = error.presence || (reason == "ERROR" ? "Cohere ended the reply with an error" : nil)
      counts = ChatFields.usage(usage)
      if billed = ChatFields.billed(usage)
        counts = counts.cost(writer.catalog_cost(billed))
      end
      writer.end(Crig::Operation::Finish.new(usage: counts, reason: reason.try { |value| ChatFields.finish(value) }, response_id: @response_id, error: error))
    end

    private def object?(text : String) : Bool
      !!Crig::JSONUtils.parse_tool_arguments(text).as_h?
    rescue JSON::ParseException
      false
    end

    private def whole(reply : JSON::Any, writer : Writer) : Crig::Wire::Flow
      @response_id = N.str(reply, "id")
      message = reply["message"]?
      raise Crig::ProviderError.from_provider_body(reply.to_json) if message.try(&.as_s?)
      if text = N.str(message, "tool_plan").presence
        plan(text, writer)
        stop(PLAN, writer)
      end
      N.arr(message, "content").each_with_index do |part, index|
        next unless part.as_h?
        content(index.to_u64, part, writer)
        stop(index.to_u64, writer)
      end
      N.arr(message, "tool_calls").each_with_index do |part, index|
        next unless part.as_h?
        call(index.to_u64, part, writer)
        stop(CALLS + index.to_u64, writer)
      end
      N.arr(message, "citations").each { |citation| cite(citation, writer) }
      end_reply(reply["usage"]?, N.str(reply, "finish_reason"), nil, writer)
    end

    private def cite(citation : JSON::Any, writer : Writer) : Nil
      index = N.str(citation, "type") == "PLAN" ? PLAN : self.class.checked(N.u64(citation, "content_index") || 0_u64)
      kind = @started[index]? || return
      if kind == :text && (wire_citation = ChatCitations.of(citation))
        writer.cite(index, wire_citation)
      end
      writer.edit(index) do |item|
        if fields = item.as_h?
          citations = fields["citations"]?.try(&.as_a?) || [] of JSON::Any
          citations << citation
          fields["citations"] = JSON::Any.new(citations)
        end
        item
      end
    end
  end
end
