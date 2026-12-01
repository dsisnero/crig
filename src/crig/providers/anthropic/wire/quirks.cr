require "./max_tokens"
require "./tool_input_streaming"

module Crig
  module Providers
    module Anthropic
      module Wire
        # Token defaults and schema capabilities for a Messages-format dialect
        # (upstream `wire::Quirks`, #2548): everything about a dialect that is
        # not its identity.
        struct Quirks
          # How `max_tokens` is defaulted when the caller sets none. Anthropic
          # requires the field, so a wire that cannot supply it fails the
          # request rather than sending one the API rejects.
          getter max_tokens : MaxTokens
          # Whether the provider implements Anthropic's constrained tool
          # schemas. A gateway that does not leaves Rig-generated tools
          # unchanged.
          getter? strict_tool_schemas : Bool
          getter tool_input_streaming : ToolInputStreaming
          getter? unsigned_thinking : Bool

          def initialize(
            @max_tokens : MaxTokens = MaxTokens.by_model,
            @strict_tool_schemas : Bool = true,
            @tool_input_streaming : ToolInputStreaming = ToolInputStreaming::Eager,
            @unsigned_thinking : Bool = false,
          )
          end

          # Anthropic's own contract.
          def self.anthropic : self
            new(MaxTokens.by_model, true)
          end

          # A gateway's contract: one documented ceiling and no constrained
          # tool schemas.
          def self.gateway : self
            new(MaxTokens.fixed(4_096), false)
          end
        end
      end
    end
  end
end
