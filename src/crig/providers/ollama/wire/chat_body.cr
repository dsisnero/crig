require "./chat_assistant"

module Crig::Providers::Ollama::Wire
  # The native request base. FinalBody owns mapped, provider and raw layers.
  class ChatBody
    alias C = Crig::Completion
    TOP_LEVEL = %w[think format keep_alive logprobs top_logprobs truncate shift]

    def initialize(@wire : Chat)
    end

    def build(request : C::Request::CompletionRequest, mode : Crig::Wire::Mode) : String
      C::Options::FinalBody.request_params(@wire.replay_target, request, C::Options::RawAt.split(TOP_LEVEL, "options")) { |input| base(request, mode, input) }.into_body
    end

    private def base(request : C::Request::CompletionRequest, mode : Crig::Wire::Mode, input : C::Options::BaseInput) : Hash(String, JSON::Any)
      validate(input)
      messages = messages(request)
      tools = request.tools.map { |tool| JSON.parse({"type" => "function", "function" => {"name" => tool.name.to_s, "description" => tool.description, "parameters" => tool.parameters}}.to_json) }
      tools.concat(input.raw_tools)
      Log.warn { "Ollama has no tool choice; `tool_choice` is ignored" } if request.tool_choice
      fields = {"model" => JSON::Any.new(request.model || @wire.model), "messages" => JSON::Any.new(messages), "stream" => JSON::Any.new(mode.streaming?)}
      fields["tools"] = JSON::Any.new(tools) unless tools.empty?
      settings(request, messages, tools.empty?, fields)
      fields
    end

    private def settings(request : C::Request::CompletionRequest, messages : Array(JSON::Any), toolless : Bool, fields : Hash(String, JSON::Any)) : Nil
      options = {} of String => JSON::Any
      options["temperature"] = JSON::Any.new(request.temperature.as(Float64)) if request.temperature
      options["num_predict"] = JSON::Any.new(request.max_tokens.as(Int64)) if request.max_tokens
      fields["options"] = JSON::Any.new(options) unless options.empty?
      if schema = request.output_schema
        fields["format"] = schema if toolless || messages.any? { |message| message["role"].as_s == "tool" }
      end
    end

    private def validate(input : C::Options::BaseInput) : Nil
      if value = input.param("keep_alive")
        unless value.raw.is_a?(String) || value.raw.is_a?(Number)
          raise Crig::EncodeError.request("Ollama `keep_alive` must be a duration string or a number of seconds")
        end
      end
      if (value = input.param("options")) && !value.as_h?
        raise Crig::EncodeError.request("Ollama `additional_params.options` must be an object")
      end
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
          if encoded = ChatAssistant.encode(turn, @wire.replay_target, ids)
            messages << encoded
          end
        in .user? then user(message, ids, messages)
        end
      end
      raise Crig::EncodeError.request("Ollama chat request has no messages after conversion") if messages.empty?
      messages
    end

    private def user(message : C::Message, ids : Crig::Providers::Internal::WireIds, messages : Array(JSON::Any)) : Nil
      texts = [] of String
      images = [] of String
      message.content.each do |entry|
        part = entry.as(C::UserContent)
        if result = part.tool_result
          push_user(texts, images, messages)
          messages << tool_message(result, ids)
        else
          user_part(part, texts, images)
        end
      end
      push_user(texts, images, messages)
    end

    private def push_user(texts : Array(String), images : Array(String), messages : Array(JSON::Any)) : Nil
      return if texts.empty? && images.empty?
      fields = {"role" => JSON::Any.new("user"), "content" => JSON::Any.new(texts.join('\n'))}
      fields["images"] = JSON::Any.new(images.map { |image| JSON::Any.new(image) }) unless images.empty?
      messages << JSON::Any.new(fields)
      texts.clear
      images.clear
    end

    private def tool_message(result : C::ToolResult, ids : Crig::Providers::Internal::WireIds) : JSON::Any
      texts = result.content.map do |part|
        part.text.try(&.text) || part.json_value.try(&.to_json) || self.class.unsendable("an image in a tool result")
      end
      JSON.parse({"role" => "tool", "content" => texts.join('\n'), "tool_name" => result.name.to_s, "tool_call_id" => ids.spell(result.call)}.to_json)
    end

    def self.unsendable(what : String) : NoReturn
      raise Crig::EncodeError.request("Ollama chat cannot carry #{what}")
    end

    def user_part(part : C::UserContent, texts : Array(String), images : Array(String)) : Nil
      case part.kind
      in .text? then texts << (part.text.try(&.text) || "")
      in .image?
        image = part.image || raise C::MessageError.new("Missing image")
        self.class.unsendable("an image that is not base64 data") unless image.data.kind.base64?
        images << (image.data.string_value || "")
      in .document?
        document = part.document || raise C::MessageError.new("Missing document")
        self.class.unsendable("a document") unless document.data.kind.string?
        texts << (document.data.string_value || "")
      in .audio?       then self.class.unsendable("audio")
      in .video?       then self.class.unsendable("video")
      in .tool_result? then self.class.unsendable("a tool result as user content")
      end
    end
  end
end
