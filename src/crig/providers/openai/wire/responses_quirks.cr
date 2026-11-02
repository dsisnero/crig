require "../responses_api"
require "../wire"

module Crig
  module Providers
    module OpenAI
      module Wire
        # What a dialect's Responses endpoint is (upstream
        # `wire::ResponsesQuirks`, #2538): where it lives, where the system
        # preamble goes, and which contract it speaks.
        #
        # The placement is not part of the contract: OpenAI's contract is
        # served with all three placements (OpenAI's own `instructions`,
        # Copilot's and OpenRouter's `system` items in `input`).
        struct ResponsesQuirks
          # The endpoint path, appended to the base URL.
          getter path : String
          # Where Rig's system instructions go in the request.
          getter system_instructions : Crig::Providers::OpenAI::SystemInstructionsPlacement
          # Which contract this dialect's endpoint speaks.
          getter contract : Crig::Providers::OpenAI::Wire::ResponsesContract
          # Whether newly constructed Responses wires normalize tools for
          # strict validation.
          getter? strict_tools_by_default : Bool

          def initialize(
            @path : String = "/responses",
            @system_instructions : Crig::Providers::OpenAI::SystemInstructionsPlacement = Crig::Providers::OpenAI::SystemInstructionsPlacement::Instructions,
            @contract : Crig::Providers::OpenAI::Wire::ResponsesContract = Crig::Providers::OpenAI::Wire::ResponsesContract::Openai,
            @strict_tools_by_default : Bool = false,
          )
          end

          # OpenAI's own Responses contract, which most dialects inherit.
          def self.openai : self
            new
          end
        end
      end
    end
  end
end
