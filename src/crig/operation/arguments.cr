require "../json_utils"

module Crig
  module Operation
    # A tool call's argument text as it arrives (upstream
    # `operation::completion::Arguments`, #2538).
    class Arguments
      # The most argument bytes one call accumulates.
      MAX_TOOL_INPUT_BYTES = 32 * 1024 * 1024

      getter text : String
      getter? overflowed : Bool
      # Whether any fragment carried a non-blank byte.
      getter? substantive : Bool
      # Arguments the provider announced when the call opened, used only when
      # no fragment arrives.
      property announced : JSON::Any?

      def initialize
        @text = ""
        @overflowed = false
        @substantive = false
        @announced = nil
      end

      def push(fragment : String) : Nil
        @substantive = true if !fragment.strip.empty?
        # Some OpenAI-compatible gateways send a literal `null` before the
        # real fragments; a non-blank fragment supersedes it.
        @text = "" if @text.strip == "null" && !fragment.strip.empty?
        if @text.bytesize + fragment.bytesize > MAX_TOOL_INPUT_BYTES
          @overflowed = true
        else
          @text += fragment
        end
      end

      # Replace argument bytes on a provider's final restatement.
      def restate(text : String) : Nil
        @text = text
      end

      # Whether the accumulated bytes already form a complete object.
      def complete? : Bool
        !@overflowed && !Crig::JSONUtils.parse_tool_arguments(@text).as_h?.nil?
      rescue JSON::ParseException
        false
      end

      # The arguments as JSON: the announced ones when no fragment arrived.
      def parse : JSON::Any
        if @text.empty? && (announced = @announced)
          return announced
        end

        arguments = Crig::JSONUtils.parse_tool_arguments(@text)
        if @overflowed
          raise JSON::ParseException.new("tool-call input exceeded the accumulation bound", 0, 0)
        end

        arguments
      end
    end
  end
end
