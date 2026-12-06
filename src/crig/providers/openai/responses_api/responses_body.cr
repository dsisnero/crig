require "../options_check"
require "./responses_input"
require "./responses_tool_choice"

module Crig::Providers::OpenAI
  # Responses' native base and layered request body (pinned mod.rs::base and
  # responses_request). Every configured Responses wire uses this encoder, and
  # the public model and WebSocket request paths build through it.
  class ResponsesBody
    alias C = Crig::Completion

    def initialize(@wire : Responses, @target : ResponsesReplayTarget)
    end

    def build(request : C::Request::CompletionRequest, streaming : Bool, websocket : Bool = false) : JSON::Any
      # A WebSocket session takes no `background`: a typed one is refused under
      # the request's policy rather than left out unseen (upstream
      # `Rewrite::NoBackground`'s refusal).
      refuse_background(request) if websocket
      final = C::Options::FinalBody.request_params(@target, request) do |layers|
        base(request, layers)
      end
      # Upstream's post-merge rewrites. Raw input remains untouched; the mode
      # owns stream; Codex owns storage and always requests ciphertext.
      body = JSON.parse(final.into_body).as_h
      if streaming
        body["stream"] = JSON::Any.new(true)
      else
        body.delete("stream")
      end
      body["store"] = JSON::Any.new(false) if @wire.contract.codex?
      if @wire.contract.codex? || body.has_key?("reasoning") || body["store"]? == JSON::Any.new(false)
        included = body["include"]?.try(&.as_a?).try(&.dup) || [] of JSON::Any
        cipher = JSON::Any.new("reasoning.encrypted_content")
        included << cipher unless included.includes?(cipher)
        body["include"] = JSON::Any.new(included)
      end
      # A WebSocket session ignores `background`; a raw one is dropped as it
      # always has been (upstream's `Rewrite::NoBackground`).
      body.delete("background") if websocket
      # OpenAI's catalog refusals read the final body, after every rewrite, as
      # upstream's `check_body` does.
      body = OptionsCheck.check_body(@wire, request, body, OptionsCheck::Endpoint::Responses)
      JSON::Any.new(body)
    end

    # Report a typed `background` as refused on a WebSocket session: an error
    # under `OnUnsupported::Error`, a warning under `OnUnsupported::Ignore`,
    # where the field is left out. A raw one is dropped by the body rewrite.
    private def refuse_background(request : C::Request::CompletionRequest) : Nil
      provider = @wire.describe.name
      sections = request.provider_options.get(provider) || return
      api = @wire.describe.api
      present = sections.any? do |name, section|
        next false unless name == C::Options::ProviderOptions::SHARED || name == api

        section.as_h?.try(&.has_key?("background")) || false
      end
      return unless present

      C::Options::Merge.refuse_option(
        @wire,
        request,
        "#{provider}.#{api}.background",
        "a WebSocket session takes no `background`",
      )
    end

    private def base(request : C::Request::CompletionRequest, layers : C::Options::BaseInput) : Hash(String, JSON::Any)
      tools = request_tools(request, layers)
      history = request.chat_history_with_documents
      if preamble = request.preamble.presence
        history = [C::Message.system(preamble)] + history
      end
      items = ResponsesInput.new(@target, tools, @wire.contract.codex? || layers.param("store") == JSON::Any.new(false)).items(history, request.model || @wire.model)
      instructions = lift_instructions(items)
      body = {"model" => JSON::Any.new(request.model || @wire.model), "input" => JSON::Any.new(items)}
      body["instructions"] = JSON::Any.new(instructions) if instructions
      if choice = ResponsesToolChoice.encode(request.tool_choice)
        body["tool_choice"] = choice
      end
      body["tools"] = JSON::Any.new(tools.map(&.to_json_value)) unless tools.empty?
      body.merge!(generation_fields(request)) unless @wire.contract.codex?
      body
    rescue error : JSON::ParseException
      raise Crig::EncodeError.request("Invalid OpenAI Responses tools payload in additional_params: #{error.message}")
    end

    private def generation_fields(request : C::Request::CompletionRequest) : Hash(String, JSON::Any)
      body = {} of String => JSON::Any
      if max_tokens = request.max_tokens
        body["max_output_tokens"] = JSON::Any.new(max_tokens)
      end
      if temperature = request.temperature
        body["temperature"] = JSON::Any.new(temperature)
      end
      if schema = request.output_schema
        body["text"] = TextConfig.structured_output(request.output_schema_name || "response_schema", OpenAI.sanitize_schema(schema)).to_json_value
      end
      body
    end

    private def request_tools(request : C::Request::CompletionRequest, layers : C::Options::BaseInput) : Array(ResponsesToolDefinition)
      tools = request.tools.map { |tool| ResponsesToolDefinition.from_tool_definition(tool) }
      layers.raw_tools.each { |tool| tools << ResponsesToolDefinition.from_json(tool.to_json) }
      tools.concat(@wire.tools)
      tools = tools.map(&.with_strict) if @wire.strict_tools?
      tools
    end

    private def lift_instructions(items : Array(JSON::Any)) : String?
      before = items.size
      lifted = [] of String
      case @wire.system_instructions
      in .instructions?
        leading = items.take_while { |item| item["role"]?.try(&.as_s?) == "system" }.size
        if leading < items.size
          lifted = items.shift(leading).map { |item| system_text(item) }
        end
      in .all_instructions?
        items.reject! do |item|
          system = item["role"]?.try(&.as_s?) == "system"
          lifted << system_text(item) if system
          system
        end
      in .input_system_messages?
      end
      if items.empty?
        message = before > 0 ? "OpenAI Responses request input must contain at least one non-system item (system messages were lifted into the top-level `instructions` field)" : "OpenAI Responses request input must contain at least one item"
        raise Crig::EncodeError.request(message)
      end
      instructions = lifted.map(&.strip).reject(&.empty?).join("\n\n")
      if gateway = @wire.instructions
        return gateway if instructions.empty?
        return "#{gateway}\n\n#{instructions}" unless instructions.includes?(gateway)
      end
      instructions.presence
    end

    private def system_text(item : JSON::Any) : String
      item["content"]?.try(&.as_a?).try(&.first?).try(&.["text"]?).try(&.as_s?) || ""
    end
  end
end
