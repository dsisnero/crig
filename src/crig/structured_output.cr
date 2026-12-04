module Crig
  # Model-facing structured-output policy shared by the agent runtimes: the
  # synthetic output tool's name and description, the instructions and
  # reprompts the model sees, and the required-field check on an answer
  # (upstream `structured_output.rs`).
  module StructuredOutput
    # The output tool's default name.
    OUTPUT_TOOL_NAME = "final_result"

    # The output tool's default description.
    OUTPUT_TOOL_DESCRIPTION =
      "Call this tool exactly once with your final answer when you are done. " \
      "Its arguments are the structured result and must satisfy the output schema."

    # The separator between the preamble and an augmentation.
    AUGMENTATION_SEPARATOR = "\n\n"

    # Appended to the preamble when the answer is asked for through the output
    # tool named `name`.
    def self.output_tool_augmentation(name : String) : String
      "When you have gathered enough information to answer, call the `#{name}` tool " \
      "exactly once with your final answer. Its arguments are the structured result and " \
      "must satisfy the required schema. Do not return the final answer as plain text."
    end

    # Appended to the preamble when the answer is asked for as prompted JSON;
    # `schema` is the schema's canonical rendering.
    def self.prompted_augmentation(schema : String) : String
      "Respond with ONLY a single JSON object that conforms to this JSON Schema. " \
      "Do not include any prose, explanation, or markdown code fences.\n#{schema}"
    end

    # The reprompt when the model answered as text instead of calling the output
    # tool named `name`.
    def self.reprompt_text_answer(name : String) : String
      "Provide your final answer by calling the `#{name}` tool with the structured " \
      "result as its arguments, not as plain text."
    end

    # The reprompt when the output tool named `name` was called without the
    # `missing` required fields.
    def self.reprompt_missing_fields(name : String, missing : Array(String)) : String
      "The `#{name}` arguments were missing required field(s): #{missing.join(", ")}. " \
      "Call `#{name}` again with every required field."
    end

    # The output tool's name for a run: the default, numbered from 1 while
    # `is_taken` reports a collision (`final_result`, `final_result_1`, ...).
    def self.output_tool_name(&is_taken : String -> Bool) : String
      name = OUTPUT_TOOL_NAME
      suffix = 1_u32
      while is_taken.call(name)
        name = "#{OUTPUT_TOOL_NAME}_#{suffix}"
        suffix += 1
      end
      name
    end

    # Whether the tool choice permits calling the output tool named `name`.
    # No choice, `Auto`, `Required`, and a `Specific` set naming it permit it.
    def self.output_tool_callable(choice : Completion::ToolChoice?, name : String) : Bool
      return true unless choice
      if choice.specific?
        choice.function_names.includes?(name)
      else
        !choice.none?
      end
    end

    # The top-level required fields of an object schema that `arguments` lacks,
    # in the schema's order. A non-object argument lacks every one.
    def self.missing_required_fields(schema : JSON::Any, arguments : JSON::Any) : Array(String)
      object = arguments.as_h?
      required = schema["required"]?.try(&.as_a?) || return [] of String
      required.compact_map(&.as_s?).reject { |name| object.try(&.has_key?(name)) }
    end

    # Whether `text` parses as JSON with every top-level required field of
    # `schema`. Without a schema any JSON passes. Field types and other schema
    # constraints are not checked.
    def self.text_satisfies_schema(schema : JSON::Any?, text : String) : Bool
      value = JSON.parse(text.strip)
      schema.nil? || missing_required_fields(schema, value).empty?
    rescue JSON::ParseException
      false
    end
  end
end
