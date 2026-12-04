require "./interactions_steps"
require "./stream_rewrite"

module Crig::Providers::Gemini::Interactions
  # One merge door for create bodies; provider/raw parameters own agent and storage.
  class InteractionsBody
    alias C = Crig::Completion

    def initialize(@wire : Wire::Interactions)
    end

    def build(request : C::Request::CompletionRequest, stream : Bool? = nil) : String
      rewrite = stream.nil? ? nil : StreamRewrite.new(stream)
      C::Options::FinalBody.request_params(@wire.replay_target, request, rewrite: rewrite) do |input|
        base(request, input)
      end.into_body
    end

    private def base(request : C::Request::CompletionRequest, input : C::Options::BaseInput) : Hash(String, JSON::Any)
      model = request.model || @wire.model
      if input.param("response_format").try { |value| !value.raw.nil? } && !input.param("response_mime_type").try { |value| !value.raw.nil? }
        raise Crig::EncodeError.request("response_mime_type is required when response_format is set")
      end
      config = {} of String => JSON::Any
      config["temperature"] = JSON::Any.new(request.temperature.as(Float64)) if request.temperature
      config["max_output_tokens"] = JSON::Any.new(request.max_tokens.as(Int64)) if request.max_tokens
      if choice = request.tool_choice
        config["tool_choice"] = tool_choice(choice)
      end
      tools = request.tools.map { |tool| JSON.parse({"type" => "function", "name" => tool.name.to_s, "description" => tool.description, "parameters" => tool.parameters}.to_json) }
      tools.concat(input.raw_tools)
      history = request.chat_history_with_documents
      history = [C::Message.system(request.preamble.as(String))] + history if request.preamble.presence
      system, history = history.partition(&.role.system?)
      body = {"input" => JSON::Any.new(InteractionsSteps.new(@wire.replay_target, model).encode(history))}
      body["generation_config"] = JSON::Any.new(config) unless config.empty?
      body["tools"] = JSON::Any.new(tools) unless tools.empty?
      body["system_instruction"] = JSON::Any.new(system.compact_map(&.rag_text).join("\n\n")) unless system.empty?
      body["model"] = JSON::Any.new(model) unless input.param("agent").try { |agent| !agent.raw.nil? }
      body
    end

    private def tool_choice(choice : C::ToolChoice) : JSON::Any
      case choice.kind
      in .auto?     then JSON::Any.new("auto")
      in .none?     then JSON::Any.new("none")
      in .required? then JSON::Any.new("any")
      in .specific? then JSON.parse({"allowed_tools" => {"mode" => "validated", "tools" => choice.function_names || [] of String}}.to_json)
      end
    end
  end
end
