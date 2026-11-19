module Crig
  module Completion
    # A provider's declared completion capabilities (upstream
    # `completion::ProviderCapabilities`, #2632). Both flags default to
    # `false`: the conservative set a provider opts out of.
    struct ProviderCapabilities
      # Whether native structured output can remain enabled with tool calls
      # without suppressing them.
      getter? composes_native_output_with_tools : Bool
      # Whether the model answers a forced tool choice (`Required` or
      # `Specific`) with an error. Rig then does not force the output tool of
      # its own structured-output flow (the extractor).
      getter? rejects_forced_tool_choice : Bool

      def initialize(
        @composes_native_output_with_tools : Bool = false,
        @rejects_forced_tool_choice : Bool = false,
      )
      end

      # Declare whether native structured output composes with tool calls.
      def with_native_output_tool_composition(supported : Bool) : self
        self.class.new(supported, @rejects_forced_tool_choice)
      end

      # Declare whether the model rejects a forced tool choice.
      def with_forced_tool_choice_rejected(rejected : Bool) : self
        self.class.new(@composes_native_output_with_tools, rejected)
      end

      # The capability set's wire form (upstream's derived serde):
      # `composes_native_output_with_tools` is always written — a `false` is a
      # stated default, not an absence — while `rejects_forced_tool_choice` is
      # omitted when false (`skip_serializing_if = "is_false"`).
      def to_json(json : JSON::Builder) : Nil
        json.object do
          json.field "composes_native_output_with_tools", @composes_native_output_with_tools
          if @rejects_forced_tool_choice
            json.field "rejects_forced_tool_choice", true
          end
        end
      end

      def self.new(pull : JSON::PullParser) : self
        value = JSON::Any.new(pull).as_h
        composed = value["composes_native_output_with_tools"]?.try(&.as_bool?)
        raise Crig::ProviderError.response("Capabilities require composes_native_output_with_tools") if composed.nil?

        new(composed.as(Bool), value["rejects_forced_tool_choice"]?.try(&.as_bool?) || false)
      end
    end
  end
end
