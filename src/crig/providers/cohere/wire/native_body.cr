require "./native_assistant"

module Crig::Providers::Cohere::Wire
  # Builds the native request after shared history preparation, then merges options.
  class NativeBody
    alias C = Crig::Completion

    def initialize(@wire : Crig::Providers::Cohere::NativeChat)
    end

    def build(request : C::Request::CompletionRequest, mode : Crig::Wire::Mode) : String
      C::Options::FinalBody.request_params(@wire.replay_target, request) { |input| base(request, mode, input) }.into_body
    end

    private def base(request : C::Request::CompletionRequest, mode : Crig::Wire::Mode, input : C::Options::BaseInput) : Hash(String, JSON::Any)
      tools = declarations(request)
      tools.concat(input.raw_tools)
      fields = {"model" => JSON::Any.new(request.model || @wire.model), "messages" => JSON::Any.new(messages(request))}
      fields["tools"] = JSON::Any.new(tools) unless tools.empty?
      if choice = request.tool_choice
        fields["tool_choice"] = JSON::Any.new(choice.kind.none? ? "NONE" : "REQUIRED") unless choice.kind.auto? || tools.empty?
      end
      fields["strict_tools"] = JSON::Any.new(true) if @wire.strict_tools?
      fields["stream"] = JSON::Any.new(true) if mode.streaming?
      settings(request, fields)
      fields["documents"] = JSON::Any.new(request.documents.map_with_index { |document, index| document_value(document, index) }) unless request.documents.empty?
      fields
    end

    private def settings(request : C::Request::CompletionRequest, fields : Hash(String, JSON::Any)) : Nil
      fields["temperature"] = JSON::Any.new(request.temperature.as(Float64)) if request.temperature
      fields["max_tokens"] = JSON::Any.new(request.max_tokens.as(Int64)) if request.max_tokens
      fields["response_format"] = JSON.parse({"type" => "json_object", "schema" => request.output_schema}.to_json) if request.output_schema
    end

    private def declarations(request : C::Request::CompletionRequest) : Array(JSON::Any)
      request.tools.select { |tool| !request.tool_choice.try(&.kind.specific?) || (request.tool_choice.try(&.function_names) || [] of String).includes?(tool.name.to_s) }.map do |tool|
        JSON.parse({"type" => "function", "function" => {"name" => tool.name.to_s, "description" => tool.description, "parameters" => tool.parameters}}.to_json)
      end
    end

    private def document_value(document : C::Request::Document, index : Int32) : JSON::Any
      data = document.additional_props.dup
      data["text"] = document.text
      sorted = {} of String => String
      data.keys.sort!.each { |key| sorted[key] = data[key] }
      JSON.parse({"id" => document.id.empty? ? "doc_#{index}" : document.id, "data" => sorted}.to_json)
    end

    private def messages(request : C::Request::CompletionRequest) : Array(JSON::Any)
      history = request.chat_history
      history = [C::Message.system(request.preamble.as(String))] + history if request.preamble.presence
      ids = Crig::Providers::Internal::WireIds.for_target(history, @wire.replay_target, request.model || @wire.model)
      messages = [] of JSON::Any
      history.each do |message|
        case message.role
        in .system? then messages << JSON.parse({"role" => "system", "content" => message.rag_text || ""}.to_json)
        in .assistant?
          turn = message.assistant_turn || raise C::MessageError.new("Missing assistant turn")
          if encoded = NativeAssistant.encode(turn, @wire.replay_target, ids)
            messages << encoded
          end
        in .user?
          user(message, ids, messages)
        end
      end
      raise Crig::EncodeError.request("Cohere chat request has no messages after conversion") if messages.empty?
      messages
    end

    private def user(message : C::Message, ids : Crig::Providers::Internal::WireIds, messages : Array(JSON::Any)) : Nil
      parts = [] of JSON::Any
      message.content.each do |entry|
        entry = entry.as(C::UserContent)
        if result = entry.tool_result
          push_user(parts, messages)
          parts = [] of JSON::Any
          content = result.content.compact_map do |part|
            text = part.text.try(&.text) || part.json_value.try(&.to_json)
            JSON.parse({"type" => "text", "text" => text}.to_json) if text
          end
          messages << JSON.parse({"role" => "tool", "tool_call_id" => ids.spell(result.call), "content" => content}.to_json)
        else
          parts << user_part(entry)
        end
      end
      push_user(parts, messages)
    end

    private def push_user(parts : Array(JSON::Any), messages : Array(JSON::Any)) : Nil
      messages << JSON.parse({"role" => "user", "content" => parts}.to_json) unless parts.empty?
    end

    def self.unsendable(what : String) : NoReturn
      raise Crig::EncodeError.request("Cohere chat cannot carry #{what} in this form")
    end

    def user_part(part : C::UserContent) : JSON::Any
      case part.kind
      in .text? then JSON.parse({"type" => "text", "text" => part.text.try(&.text) || ""}.to_json)
      in .image?
        image = part.image || raise C::MessageError.new("Missing image")
        url = image.data.string_value || ""
        if image.data.kind.base64? && (media = image.media_type)
          url = "data:#{C::MimeType.image_to_mime_type(media)};base64,#{url}"
        elsif !image.data.kind.url?
          self.class.unsendable("an image")
        end
        JSON.parse({"type" => "image_url", "image_url" => {"url" => url}}.to_json)
      in .document?
        document = part.document || raise C::MessageError.new("Missing document")
        self.class.unsendable("a document") unless document.data.kind.string? && document.media_type != C::DocumentMediaType::PDF
        JSON.parse({"type" => "text", "text" => document.data.string_value || ""}.to_json)
      in .audio?       then self.class.unsendable("audio")
      in .video?       then self.class.unsendable("a video")
      in .tool_result? then self.class.unsendable("a tool result as a content part")
      end
    end
  end
end
