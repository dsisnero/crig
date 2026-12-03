require "./messages_history"
require "./messages_cache"

module Crig::Providers::Anthropic::Wire
  # The Messages request encoder shared by configured and public models.
  class MessagesBody
    alias C = Crig::Completion

    def initialize(@wire : Messages)
      @target = @wire.replay_target
    end

    def build(request : C::Request::CompletionRequest, streaming : Bool) : JSON::Any
      model = request.model || @wire.model
      tokens = request.max_tokens || (model == @wire.model ? @wire.default_max_tokens : @wire.provider.dialect.default_max_tokens(model) || @wire.default_max_tokens)
      raise Crig::EncodeError.request("`max_tokens` must be set for Anthropic") unless tokens
      final = C::Options::FinalBody.request_params(@target, request) do |input|
        base(request, model, tokens, input)
      end
      body = JSON.parse(final.into_body).as_h
      if @target.drops_unbound?(model, body["thinking"]?)
        binding = JSON.parse(%({"prefix_mismatch_behavior":"drop_block"}))
        if thinking = body["thinking"]?
          if fields = thinking.as_h?
            fields["block_binding"] ||= binding
          end
        else
          body["thinking"] = JSON::Any.new({"type" => JSON::Any.new("adaptive"), "block_binding" => binding})
        end
      end
      if streaming
        body["stream"] = JSON::Any.new(true)
        if body["tools"]?.try(&.as_a?).try(&.empty?) != false
          body.delete("tool_choice")
        else
          body["tool_choice"] ||= JSON.parse(%({"type":"auto"}))
        end
      end
      JSON::Any.new(body)
    end

    private def messages(history : Array(C::Message), ids : Crig::Providers::Internal::WireIds) : Array(JSON::Any)
      history.compact_map do |message|
        parts = if message.role.system?
                  [MessagesContent.text(message.rag_text || "")]
                else
                  message.content.compact_map do |part|
                    case part
                    in C::AssistantContent then MessagesContent.assistant(part, @target, ids)
                    in C::UserContent      then MessagesContent.user(part, ids)
                    end
                  end
                end
        next if parts.empty?
        JSON::Any.new({"role" => JSON::Any.new(message.role.to_s.downcase), "content" => JSON::Any.new(parts)})
      end
    end

    private def tools(request : C::Request::CompletionRequest, input : C::Options::BaseInput) : Array(JSON::Any)
      tools = request.tools.map do |tool|
        strict = @wire.strict_tools? && @wire.provider.dialect.quirks.strict_tool_schemas?
        schema = strict ? Anthropic.sanitize_strict_tool_schema(tool.parameters) : tool.parameters
        fields = {"name" => JSON::Any.new(tool.name.to_s), "description" => JSON::Any.new(tool.description), "input_schema" => schema}
        fields["strict"] = JSON::Any.new(true) if strict
        fields["eager_input_streaming"] = JSON::Any.new(true) if @wire.tool_input_streaming.eager?
        JSON::Any.new(fields)
      end
      tools.concat(input.raw_tools)
    end

    private def tool_choice(choice : C::ToolChoice) : JSON::Any
      case choice.kind
      in .auto?     then JSON.parse(%({"type":"auto"}))
      in .none?     then JSON.parse(%({"type":"none"}))
      in .required? then JSON.parse(%({"type":"any"}))
      in .specific?
        names = choice.function_names
        raise Crig::EncodeError.request("Only one tool may be specified to be used by Claude") unless names.size == 1
        JSON.parse({"type" => "tool", "name" => names.first}.to_json)
      end
    end

    private def generation_fields(body : Hash(String, JSON::Any), request : C::Request::CompletionRequest) : Nil
      if temperature = request.temperature
        body["temperature"] = JSON::Any.new(temperature)
      end
      if choice = request.tool_choice
        body["tool_choice"] = tool_choice(choice)
      end
      if schema = request.output_schema
        body["output_config"] = JSON.parse({"format" => {"type" => "json_schema", "schema" => Anthropic.sanitize_schema(schema)}}.to_json)
      end
    end

    private def base(request : C::Request::CompletionRequest, model : String, tokens : Int, input : C::Options::BaseInput) : Hash(String, JSON::Any)
      history = request.chat_history_with_documents
      if preamble = request.preamble.presence
        history = [C::Message.system(preamble)] + history
      end
      system, remaining = MessagesHistory.split(history, @target.later_system(model).in_place?)
      ids = Crig::Providers::Internal::WireIds.for_target(remaining, @target, model)
      messages = messages(remaining, ids)
      tools = tools(request, input)
      MessagesCache.apply(@wire, !input.cache.nil? && @target.provider == "minimax", input.param("cache_control"), system, messages, tools)
      body = {"model" => JSON::Any.new(model), "messages" => JSON::Any.new(messages), "max_tokens" => JSON::Any.new(tokens.to_i64)}
      body["system"] = JSON::Any.new(system) unless system.empty?
      body["tools"] = JSON::Any.new(tools) unless tools.empty?
      generation_fields(body, request)
      if input.param("container").nil? && (container = MessagesHistory.container(remaining))
        body["container"] = JSON::Any.new(container)
      end
      body
    end
  end
end
