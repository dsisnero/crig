require "./chat_record"
require "./inline_thinking"

module Crig::Providers::Ollama::Wire
  alias Writer = Crig::Wire::Out(Crig::Operation::Completion, Crig::Streaming::StreamEvent, Crig::Operation::Finish, Crig::Operation::Turn)

  # Raw indexed native decoder; only a true done record ends the reply.
  class ChatDecoder < Crig::Wire::Decoder(Crig::Operation::Completion, ChatRecord, Crig::HttpClient::WireFrame, Writer)
    @split = InlineThinking.new
    @called = false
    @model : String?

    def classify(frame : Crig::HttpClient::WireFrame) : Crig::Wire::WireEvent(ChatRecord)
      Crig::Providers::Internal::Wire.classify_marker_keyed_frame(frame.as_str, %w[message done error]) { |json| ChatRecord.new(Crig::JSONUtils.parse_full_width(json)) }
    end

    def decode(event : ChatRecord, writer : Writer) : Crig::Wire::Flow
      record = event.fields
      if (error = record["error"]?) && !error.raw.nil?
        raise Crig::ProviderError.from_provider_body(JSON::Any.new({"error" => error}).to_json)
      end
      if (model = Crig::JSONUtils::Lenient.str(record, "model")) && !model.empty?
        @model = model
      end
      message = record["message"]?
      if (thinking = Crig::JSONUtils::Lenient.str(message, "thinking")) && !thinking.empty?
        @split.release(writer)
        InlineThinking.reason(thinking, writer)
      end
      if (content = Crig::JSONUtils::Lenient.str(message, "content")) && !content.empty?
        @split.content(content, writer)
      end
      message.try(&.as_h?).try(&.["tool_calls"]?).try(&.as_a?).try(&.each { |item| call(item, writer) })
      return Crig::Wire::Flow::More unless record["done"]?.try(&.as_bool?) == true
      @split.release(writer)
      writer.end_run
      reason = Crig::JSONUtils::Lenient.str(record, "done_reason").try { |value| finish(value) }
      writer.end(Crig::Operation::Finish.new(usage: ChatRecord.usage(record), reason: reason, model: @model))
    end

    private def finish(reason : String) : Crig::Completion::FinishReason
      value = reason == "stop" && @called ? "tool_calls" : reason
      Crig::Completion::FinishReason.from_wire(value)
    end

    private def call(item : JSON::Any, writer : Writer) : Nil
      function = item.as_h?.try(&.["function"]?)
      name = Crig::JSONUtils::Lenient.str(function, "name") || ""
      return if name.empty?
      arguments = function.try(&.as_h?).try(&.["arguments"]?)
      text = arguments.nil? || arguments.raw.nil? ? "{}" : arguments.as_s? || arguments.to_json
      @split.release(writer)
      writer.end_run
      @called = true
      id = Crig::JSONUtils::Lenient.str(item, "id") || ""
      index = writer.fresh_index
      writer.open(index, Crig::Operation::Block.call(Crig::Completion::CallId.from_wire(id), name), item)
      writer.push(index, text)
      writer.finish(index)
    end
  end
end
