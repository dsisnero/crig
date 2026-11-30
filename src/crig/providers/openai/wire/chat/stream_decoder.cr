require "json"
require "./event"
require "./quirks"
require "./native_fields"
require "./fragments"
require "./reasoning_details"
require "./reported"
require "./open_call"
require "../../../internal/wire"
require "../../../internal/openai_chat_completions_compatible"
require "../../../../wire/decoder"
require "../../../../wire/out"
require "../../../../operation/completion"
require "../../../../operation/call_fragment"

module Crig::Providers::OpenAI::Wire::Chat
  alias Writer = Crig::Wire::Out(Crig::Operation::Completion, Crig::Streaming::StreamEvent, Crig::Operation::Finish, Crig::Operation::Turn)

  # One native indexed state machine for unary and streamed Chat (pinned chat.rs).
  class StreamDecoder < Crig::Wire::Decoder(Crig::Operation::Completion, ChatEvent, Crig::HttpClient::WireFrame, Writer)
    alias N = NativeFields
    alias C = Crig::Completion
    alias Block = Crig::Operation::Block
    getter quirks : Quirks
    @writing : {Bool, UInt64}? = nil
    @thinking_text = ""
    @reasoning : UInt64? = nil
    @reasoning_field : String? = nil
    @reasoning_text = ""
    @reasoning_details = {} of String => JSON::Any
    @audio_id : JSON::Any? = nil
    @calls = [] of OpenCall
    @usage : JSON::Any? = nil
    @reply_fields = {} of String => JSON::Any
    @first_text : UInt64? = nil
    @last_text : UInt64? = nil
    @turn_citations = [] of Crig::Wire::WireCitation
    @finish : C::FinishReason? = nil
    @response_id : String? = nil
    @response_model : String? = nil
    @ended = false
    @chunked = false

    def initialize(@quirks : Quirks = Quirks.openai)
    end

    def classify(frame : Crig::HttpClient::WireFrame) : Crig::Wire::WireEvent(ChatEvent)
      data = frame.as_str
      return Crig::Wire::WireEvent(ChatEvent).known(ChatEvent.done) if data == "[DONE]"
      if error = Crig::Providers::Internal::OpenAICompatible.provider_response_from_compatible_sse_data(data)
        return Crig::Wire::WireEvent(ChatEvent).known(ChatEvent.failure(error))
      end
      if @quirks.accepts_bare_string_reply? && (text = bare_string(data))
        return Crig::Wire::WireEvent(ChatEvent).known(ChatEvent.bare_text(text))
      end
      Crig::Providers::Internal::Wire.classify_chat_completions_frame(data) { |payload| JSON.parse(payload) }.map do |raw|
        object = N.str(raw, "object")
        whole = object ? object == "chat.completion" : N.array(raw, "choices").any? { |choice| N.value(choice, "message").try(&.as_h?) }
        whole ? ChatEvent.whole(raw) : ChatEvent.chunk(raw)
      end
    end

    private def bare_string(data : String) : String?
      JSON.parse(data).as_s?
    rescue JSON::ParseException
      nil
    end

    def decode(event : ChatEvent, writer : Writer) : Crig::Wire::Flow
      case event.kind
      in .chunk?
        @chunked = true
        chunk((event.chunk || raise("missing chunk")), writer)
        Crig::Wire::Flow::More
      in .whole? then whole((event.whole || raise("missing whole")), writer)
      in .done?
        if !@ended && @chunked && @quirks.done_without_finish_reason?
          @finish = C::FinishReason.new(@calls.empty? ? C::FinishReason::Kind::Stop : C::FinishReason::Kind::ToolCalls)
          @ended = true
        end
        finish(writer)
      in .bare_text?
        @ended = true
        @finish = C::FinishReason.new(C::FinishReason::Kind::Stop)
        write(false, event.text || "", writer)
        end_reply(writer)
      in .failure? then raise(event.failure || Crig::ProviderError.response("missing failure"))
      end
    end

    def eof(writer : Writer) : Crig::Wire::Flow
      finish(writer)
    end

    private def absorb(frame : JSON::Any) : JSON::Any?
      @response_id = N.str(frame, "id") || @response_id
      @response_model = N.str(frame, "model") || @response_model
      choice = N.array(frame, "choices").find { |choice| (index = N.count(choice, "index")).nil? || index == 0 }
      @usage = N.value(frame, "usage") || N.value(choice, "usage") || @usage
      Reported::REPLY_FIELDS.each do |key|
        value = N.value(frame, key)
        @reply_fields[key] = value if value && !value.raw.nil?
      end
      return unless choice
      absorb_finish(choice)
      choice
    end

    private def absorb_finish(choice : JSON::Any) : Nil
      reason = N.str(choice, "finish_reason").presence
      mapped = reason ? finish_reason(reason) : nil
      if !mapped && @quirks.native_finish_reason? && (native = N.str(choice, "native_finish_reason").presence)
        mapped = native_finish_reason(native)
      end
      if mapped
        @finish = mapped
        @ended = true
      end
    end

    private def chunk(frame : JSON::Any, writer : Writer) : Nil
      choice = absorb(frame) || return
      if delta = N.value(choice, "delta").try(&.as_h?)
        delta(JSON::Any.new(delta), writer)
      end
      close_calls(writer, false) if @finish.try(&.kind.tool_calls?)
    end

    private def whole(frame : JSON::Any, writer : Writer) : Crig::Wire::Flow
      choice = absorb(frame) || raise Crig::ProviderError.response("Response contained no choices")
      message = N.value(choice, "message").try(&.as_h?) || raise Crig::ProviderError.response("Response did not contain a valid message or tool call")
      @ended = true
      N.array(JSON::Any.new(message), "tool_calls").each_with_index do |call, index|
        call.as_h?.try { |fields| fields["index"] = JSON::Any.new(index.to_i64) }
      end
      delta(JSON::Any.new(message), writer)
      close_calls(writer, true)
      end_reply(writer)
    end

    private def delta(delta : JSON::Any, writer : Writer) : Nil
      if key = %w[reasoning_content reasoning reasoning_text].find { |key| N.str(delta, key).presence }
        reason(N.str(delta, key) || "", writer)
        @reasoning_field ||= key
      end
      details = N.array(delta, "reasoning_details")
      unless details.empty?
        reason("", writer)
        ReasoningDetails.merge(@reasoning_details, details)
      end
      audio = N.value(delta, "audio")
      @audio_id = N.value(audio, "id") || @audio_id
      content = N.value(delta, "content")
      if parts = content.try(&.as_a?)
        parts.each { |part| part(part, writer) }
      elsif content.try(&.as_h?)
        part((content || raise("missing content")), writer)
      else
        text = N.str(delta, "content").presence || N.str(delta, "refusal").presence || N.str(audio, "transcript")
        write(false, text, writer) if text && !text.empty?
      end
      N.array(delta, "images").each { |image| image(image, writer) }
      N.array(delta, "tool_calls").each { |call| call(call, writer) }
      @turn_citations.concat(N.array(delta, "annotations").compact_map { |entry| Reported.annotation_source(entry) })
      cite_turn(writer)
    end

    private def cite_turn(writer : Writer) : Nil
      if at = @first_text
        @turn_citations.each { |citation| writer.cite(at, citation) }
        @turn_citations.clear
      end
    end

    private def reason(text : String, writer : Writer) : Nil
      at = @reasoning
      unless at
        at = writer.fresh_index
        writer.open(at, Block.reasoning, JSON::Any.new(nil))
        writer.lead(at)
        @reasoning = at
      end
      @reasoning_text += text
      writer.push(at, text)
    end

    private def close_reasoning(writer : Writer) : Nil
      at = @reasoning || return
      @reasoning = nil
      item = @reasoning_details
      @reasoning_details = {} of String => JSON::Any
      if field = @reasoning_field
        item[field] = JSON::Any.new(@reasoning_text)
      end
      @reasoning_field = nil
      @reasoning_text = ""
      writer.edit(at) { |_| JSON::Any.new(item) }
      writer.finish(at)
    end

    private def write(thinking : Bool, text : String, writer : Writer) : Nil
      writing = @writing
      unless writing && writing[0] == thinking
        close_writing(writer)
        at = writer.fresh_index
        unless thinking
          @first_text ||= at
          @last_text = at
        end
        writer.open(at, thinking ? Block.reasoning : Block.text, JSON::Any.new(nil))
        writing = {thinking, at}
        @writing = writing
      end
      @thinking_text += text if thinking
      writer.push(writing[1], text)
    end

    private def close_writing(writer : Writer) : Nil
      thinking, at = @writing || return
      @writing = nil
      if thinking
        text = @thinking_text
        @thinking_text = ""
        item = JSON::Any.new({"type" => JSON::Any.new("thinking"), "thinking" => JSON::Any.new([JSON::Any.new({"type" => JSON::Any.new("text"), "text" => JSON::Any.new(text)})])})
        writer.edit(at) { |_| item }
      elsif audio = @audio_id
        @audio_id = nil
        writer.edit(at) { |_| JSON::Any.new({"audio" => JSON::Any.new({"id" => audio})}) }
      end
      writer.finish(at)
    end

    private def end_reply(writer : Writer) : Crig::Wire::Flow
      close_writing(writer)
      close_reasoning(writer)
      cite_turn(writer)
      if at = @first_text
        Reported.listed(@reply_fields).each { |citation| writer.cite(at, citation) }
      end
      writer.end(Crig::Operation::Finish.new(usage: N.usage(@usage, @quirks, Reported.cost(@usage, @reply_fields)), reason: @finish, response_id: @response_id, model: @response_model))
    end

    private def finish(writer : Writer) : Crig::Wire::Flow
      raise Crig::ProviderError.truncated unless @ended
      close_calls(writer, true)
      end_reply(writer)
    end

    private def finish_reason(reason : String) : C::FinishReason
      @quirks.finishes[reason]? || case reason
      when "end", "eos", "stop_sequence" then C::FinishReason.new(C::FinishReason::Kind::Stop)
      else                                    C::FinishReason.from_wire(reason)
      end
    end

    private def native_finish_reason(reason : String) : C::FinishReason
      kind = case reason.downcase
             when "stop", "end_turn", "stop_sequence", "complete", "completed"          then C::FinishReason::Kind::Stop
             when "length", "max_tokens", "max_output_tokens", "model_length"           then C::FinishReason::Kind::Length
             when "tool_calls", "function_call", "tool_use"                             then C::FinishReason::Kind::ToolCalls
             when "content_filter", "safety", "blocklist", "prohibited_content", "spii" then C::FinishReason::Kind::ContentFilter
             else                                                                            C::FinishReason::Kind::Other
             end
      C::FinishReason.new(kind, kind.other? ? reason.downcase : nil)
    end
  end
end

require "./stream_decoder/parts"
require "./stream_decoder/calls"
