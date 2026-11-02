module Crig
  module Providers
    module OpenAI
      # Converts a completion request into the Responses API request a
      # configured endpoint takes (upstream `ResponsesRequestParams` and its
      # `TryFrom` impl, #2538). Client-free, so the unary model and the
      # Responses wire build the same turn the same way.
      struct ResponsesRequestBuilder
        # The model the endpoint is addressed with when the request names
        # none.
        getter model : String
        # Where the lifted system instructions go.
        getter system_instructions_placement : SystemInstructionsPlacement
        # Whether the request's function schemas are normalized for strict
        # validation.
        getter? strict_tools : Bool

        def initialize(
          @model : String,
          @system_instructions_placement : SystemInstructionsPlacement = SystemInstructionsPlacement::Instructions,
          @strict_tools : Bool = false,
        )
        end

        # ameba:disable Metrics/CyclomaticComplexity
        def build(request : Crig::Completion::Request::CompletionRequest) : CompletionRequest
          input_items = [] of InputItem
          instructions = [] of String
          if preamble = request.preamble
            if @system_instructions_placement.input_system_messages?
              input_items << InputItem.system_message(preamble)
            else
              instructions << preamble
            end
          end

          if documents = request.normalized_documents
            input_items.concat(InputItem.from_completion_message(documents))
          end

          lifting_system_messages = true
          lifted_system_messages = false
          request.chat_history.each do |message|
            lift_system_message = case @system_instructions_placement
                                  in .instructions?
                                    lifting_system_messages && message.role.system?
                                  in .all_instructions?
                                    message.role.system?
                                  in .input_system_messages?
                                    false
                                  end
            if lift_system_message
              instructions << (message.rag_text || "")
              lifted_system_messages = true
              next
            end
            lifting_system_messages = false
            input_items.concat(InputItem.from_completion_message(message))
          end

          if input_items.empty?
            message = if lifted_system_messages
                        "OpenAI Responses request input must contain at least one non-system item (system messages were lifted into the top-level `instructions` field)"
                      else
                        "OpenAI Responses request input must contain at least one item"
                      end
            raise Crig::Completion::CompletionError.new(message)
          end

          additional_parameters = if additional_params = request.additional_params
                                    parse_additional_parameters(additional_params)
                                  else
                                    AdditionalParameters.new
                                  end
          additional_parameters = additional_parameters.ensure_reasoning_include

          completion_request = CompletionRequest.new(
            input: Crig::OneOrMany(InputItem).many(input_items),
            model: request.model || @model,
            # Upstream joins the lifted system texts with a blank line, so each
            # reads as its own instruction paragraph.
            instructions: instructions.empty? ? nil : instructions.join("\n\n"),
            max_output_tokens: request.max_tokens,
            temperature: request.temperature,
            tool_choice: convert_tool_choice(request.tool_choice),
            tools: request.tools.map do |tool|
              definition = ResponsesToolDefinition.from_tool_definition(tool)
              @strict_tools ? definition.with_strict : definition
            end,
            additional_parameters: additional_parameters,
          )

          if output_schema = request.output_schema
            completion_request = completion_request.with_structured_outputs(
              request.output_schema_name || "response_schema",
              OpenAI.sanitize_schema(output_schema)
            )
          end

          completion_request
        end

        # ameba:enable Metrics/CyclomaticComplexity

        private def parse_additional_parameters(value : JSON::Any) : AdditionalParameters
          unless value.raw.is_a?(Hash)
            raise Crig::Completion::CompletionError.new("Invalid OpenAI Responses additional_params payload")
          end

          AdditionalParameters.from_json_value(value)
        end

        private def convert_tool_choice(tool_choice : Crig::Completion::ToolChoice?) : JSON::Any?
          return unless tool_choice

          case tool_choice.kind
          in .auto?
            JSON::Any.new("auto")
          in .none?
            JSON::Any.new("none")
          in .required?
            JSON::Any.new("required")
          in .specific?
            names = tool_choice.function_names
            raise Crig::Completion::CompletionError.new("OpenAI Responses specific tool choice requires at least one function name") if names.empty?

            if names.size == 1
              JSON.parse(%({"type":"function","name":#{names.first.to_json}}))
            else
              JSON.parse({
                "type"  => "allowed_tools",
                "mode"  => "required",
                "tools" => names.map { |name| {"type" => "function", "name" => name} },
              }.to_json)
            end
          end
        end
      end
    end
  end
end
