require "./generate_content_parts"
require "./generate_content_cache"

module Crig::Providers::Gemini::Wire
  # The configured REST wire encodes prepared history through native parts.
  class GenerateContentBody
    alias C = Crig::Completion

    def initialize(@wire : GenerateContent)
      @target = @wire.replay_target
    end

    def build(request : C::Request::CompletionRequest) : String
      C::Options::FinalBody.request_params(@target, request, rewrite: GenerateContentCache.new(@wire.cached_content)) do |input|
        base(request, input)
      end.into_body
    end

    private def base(request : C::Request::CompletionRequest, input : C::Options::BaseInput) : Hash(String, JSON::Any)
      model = request.model || @wire.model
      history = request.chat_history_with_documents
      history = [C::Message.system(request.preamble.as(String))] + history if request.preamble.presence
      system, history = history.partition(&.role.system?)
      system_parts = system.compact_map(&.rag_text).reject(&.empty?).map { |text| GenerateContentParts.text(text) }
      reject_twice(!system_parts.empty?, %w[systemInstruction system_instruction], "system instruction twice: as a preamble or system message", input)
      reject_twice(!request.tool_choice.nil?, %w[toolConfig tool_config], "tool choice twice: as `tool_choice`, which Gemini merges,", input)
      tools = declarations(request)
      tools.concat(input.raw_tools)
      contents = contents(history, model)
      drop_finished_signatures(contents) if @wire.thought_replay.current_turn?
      config = {} of String => JSON::Any
      config["temperature"] = JSON::Any.new(request.temperature.as(Float64)) if request.temperature
      config["maxOutputTokens"] = JSON::Any.new(request.max_tokens.as(Int64)) if request.max_tokens
      if schema = request.output_schema
        config["responseMimeType"] = JSON::Any.new("application/json")
        config["responseJsonSchema"] = schema
      end
      body = {
        "contents"          => JSON::Any.new(contents),
        "generationConfig"  => config.empty? ? JSON::Any.new(nil) : JSON::Any.new(config),
        "safetySettings"    => JSON::Any.new(nil),
        "toolConfig"        => calling_config(request.tool_choice),
        "systemInstruction" => system_parts.empty? ? JSON::Any.new(nil) : JSON.parse({"parts" => system_parts, "role" => "model"}.to_json),
      }
      body["tools"] = JSON::Any.new(tools) unless tools.empty?
      body
    end

    private def reject_twice(set : Bool, keys : Array(String), what : String, input : C::Options::BaseInput) : Nil
      return unless set
      keys.each do |key|
        if input.param(key).try { |value| !value.raw.nil? }
          raise Crig::EncodeError.request("a Gemini request set the #{what} and as `additional_params.#{key}`. Set it one way or the other")
        end
      end
    end

    private def declarations(request : C::Request::CompletionRequest) : Array(JSON::Any)
      return [] of JSON::Any if request.tools.empty?
      entries = request.tools.map do |tool|
        fields = {"name" => JSON::Any.new(tool.name.to_s), "description" => JSON::Any.new(tool.description)}
        fields["parametersJsonSchema"] = tool.parameters unless tool.parameters.raw.nil?
        JSON::Any.new(fields)
      end
      [JSON::Any.new({"functionDeclarations" => JSON::Any.new(entries), "codeExecution" => JSON::Any.new(nil)})]
    end

    private def calling_config(choice : C::ToolChoice?) : JSON::Any
      return JSON::Any.new(nil) unless choice
      mode = case choice.kind
             in .auto?                 then "AUTO"
             in .none?                 then "NONE"
             in .required?, .specific? then "ANY"
             end
      fields = {"mode" => JSON::Any.new(mode)}
      fields["allowed_function_names"] = JSON::Any.new((choice.function_names || [] of String).map { |name| JSON::Any.new(name.to_s) }) if choice.kind.specific?
      JSON::Any.new({"functionCallingConfig" => JSON::Any.new(fields)})
    end

    private def push(contents : Array(JSON::Any), role : String, parts : Array(JSON::Any)) : Nil
      contents << JSON.parse({"role" => role, "parts" => parts}.to_json) unless parts.empty?
    end

    private def contents(history : Array(C::Message), model : String) : Array(JSON::Any)
      ids = Crig::Providers::Internal::WireIds.for_target(history, @target, model)
      with_ids = GenerateContentReplayTarget.takes_ids?(model)
      contents = [] of JSON::Any
      history.each do |message|
        if message.role.assistant?
          parts = message.content.compact_map { |part| GenerateContentParts.assistant(part.as(C::AssistantContent), @target, ids, model) }
          push(contents, "model", parts)
        else
          parts = [] of JSON::Any
          responses = false
          message.content.each do |part|
            part = part.as(C::UserContent)
            response = part.kind.tool_result?
            if response != responses
              push(contents, "user", parts)
              parts = [] of JSON::Any
            end
            responses = response
            parts << GenerateContentParts.user(part, ids, with_ids)
          end
          push(contents, "user", parts)
        end
      end
      contents
    end

    private def drop_finished_signatures(contents : Array(JSON::Any)) : Nil
      current = contents.rindex do |content|
        parts = content["parts"].as_a
        content["role"].as_s == "user" && parts.any?(&.as_h.has_key?("text")) && !parts.any?(&.as_h.has_key?("functionResponse"))
      end
      contents.first(current || 0).each do |content|
        content["parts"].as_a.each { |part| part.as_h?.try(&.delete("thoughtSignature")) }
      end
    end
  end
end
