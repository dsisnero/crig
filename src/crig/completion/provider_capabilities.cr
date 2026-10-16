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
    end
  end
end
