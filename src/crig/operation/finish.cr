require "../completion"

module Crig
  module Operation
    # What the provider sends when it ends a completion reply (upstream
    # `operation::Finish`, #2538).
    #
    # Every field is optional because a provider need not report it: an
    # absent counter stays absent, and an absent id stays nil.
    struct Finish
      # Token usage the provider reported.
      getter usage : Crig::Completion::Usage
      # Why the model stopped, when the provider said.
      getter reason : Crig::Completion::FinishReason?
      # The assistant message id, for replay. A message id the decoder
      # recorded while the reply was open outranks it.
      getter message_id : String?
      # The response id. Never replayed as a message id.
      getter response_id : String?
      # The model the provider reports.
      getter model : String?
      getter error : String?

      def initialize(
        @usage : Crig::Completion::Usage = Crig::Completion::Usage.new,
        @reason : Crig::Completion::FinishReason? = nil,
        @message_id : String? = nil,
        @response_id : String? = nil,
        @model : String? = nil,
        @error : String? = nil,
      )
      end
    end
  end
end
