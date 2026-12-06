require "../../../../completion/request"
require "../../../../completion/message"
require "../../../../encode_error"
require "../../completion"
require "./quirks"
require "./passthrough_tools"

module Crig::Providers::OpenAI::Wire::Chat
  # The Chat Completions request body, built from the canonical request and the
  # dialect's rules (upstream `providers/openai/wire/chat.rs::base` and
  # `request_body`). The history arrives already encoded, so a dialect's
  # history policy lives in one encoder rather than here.
  module Body
    alias CanonicalRequest = Crig::Completion::Request::CompletionRequest

    # `request` as the Chat body `model` names, with `messages` as its already
    # encoded history. A dialect that does not take tools drops the typed ones
    # (raw passthrough tools still reach it), and `response_format` waits for a
    # tool result when the dialect cannot take both at once.
    def self.build(
      model : String,
      request : CanonicalRequest,
      quirks : Quirks,
      messages : JSON::Any,
      *,
      strict_tools : Bool = false,
      modern_output_cap : Bool = false,
      ignore_additional_params : Bool = false,
      history_has_tool_result : Bool = false,
    ) : JSON::Any
      raw_params = ignore_additional_params ? nil : request.additional_params
      tools = if quirks.supports_tools?
                request.tools.map do |tool|
                  definition = Crig::Providers::OpenAI::Chat::ToolDefinition.from_tool(tool)
                  strict_tools ? definition.with_strict : definition
                end
              else
                [] of Crig::Providers::OpenAI::Chat::ToolDefinition
              end

      # Native wires append every passthrough tool unchanged, after the typed
      # ones (upstream `Chat::base`).
      additional = PassthroughTools.merge(raw_params, tools)
      raw_tools_present = !!additional.try(&.["tools"]?).try(&.as_a?).try { |entries| !entries.empty? }
      tool_choice = if quirks.supports_tools?
                      tool_choice_from(request.tool_choice, tools, raw_tools_present)
                    end

      additional = response_format_params(
        additional,
        request.output_schema,
        quirks,
        !tools.empty? || raw_tools_present,
        history_has_tool_result,
      )

      payload = Crig::Providers::OpenAI.build_json_any do |json|
        json.object do
          json.field "model", model
          json.field "messages" { messages.to_json(json) }
          unless tools.empty?
            json.field "tools" do
              json.array { tools.each(&.to_json_value.to_json(json)) }
            end
          end
          if choice = tool_choice
            json.field "tool_choice" { choice.to_wire.to_json(json) }
          end
          json.field "temperature", request.temperature unless request.temperature.nil?
          if capped = request.max_tokens.try(&.to_i64)
            json.field "max_tokens", capped
          end
        end
      end

      merged = if extra = additional
                 JSON.parse(Crig::Providers::OpenAI.merge_json_hashes(payload.as_h, extra.as_h).to_json)
               else
                 payload
               end
      modern_output_cap ? Crig::Providers::OpenAI.rename_output_cap(merged) : merged
    end

    # The Chat `tool_choice`, or nil when no tool is advertised: the wire
    # refuses a choice beside an empty `tools` (upstream #2613).
    def self.tool_choice_from(
      request_choice : Crig::Completion::ToolChoice?,
      tools : Array(Crig::Providers::OpenAI::Chat::ToolDefinition),
      raw_tools_present : Bool = false,
    ) : Crig::Providers::OpenAI::Chat::ToolChoice?
      return if tools.empty? && !raw_tools_present

      request_choice.try do |choice|
        case choice.kind
        in .auto?     then Crig::Providers::OpenAI::Chat::ToolChoice.auto
        in .none?     then Crig::Providers::OpenAI::Chat::ToolChoice.none
        in .required? then Crig::Providers::OpenAI::Chat::ToolChoice.required
        in .specific?
          # A provider on this wire forces exactly one function by name; a
          # caller naming several has no single spelling.
          names = choice.function_names
          unless names.size == 1
            raise Crig::EncodeError.request(
              "Provider only supports forcing exactly one specific tool"
            )
          end
          Crig::Providers::OpenAI::Chat::ToolChoice.function(names.first.to_s)
        end
      end
    end

    # The `response_format` block merged into the request's additional params,
    # or `additional_params` unchanged when the schema is absent, unsupported,
    # or deferred until a tool result exists (upstream #2613).
    private def self.response_format_params(
      additional_params : JSON::Any?,
      output_schema : JSON::Any?,
      quirks : Quirks,
      has_tools : Bool,
      history_has_tool_result : Bool,
    ) : JSON::Any?
      return additional_params unless output_schema
      return additional_params unless quirks.supports_response_format?
      if has_tools && !quirks.response_format_with_tools? && !history_has_tool_result
        return additional_params
      end

      schema = Crig::Providers::OpenAI.sanitize_schema(output_schema)
      response_format = Crig::Providers::OpenAI.build_json_any do |json|
        json.object do
          json.field "response_format" do
            json.object do
              json.field "type", "json_schema"
              json.field "json_schema" do
                json.object do
                  json.field "name", output_schema["title"]?.try(&.as_s?) || "response_schema"
                  json.field "strict", true
                  json.field "schema" { schema.to_json(json) }
                end
              end
            end
          end
        end
      end
      if existing = additional_params
        JSON.parse(Crig::Providers::OpenAI.merge_json_hashes(existing.as_h, response_format.as_h).to_json)
      else
        response_format
      end
    end
  end
end
