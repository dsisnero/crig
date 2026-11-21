require "json"

module Crig
  module Providers
    module Gemini
      module Interactions
        # One decoded frame of an Interactions reply (upstream
        # `streaming::InteractionsEvent`): a tagged SSE event, or the whole
        # interaction resource a unary reply delivers as one document.
        struct InteractionsEvent
          enum Kind
            Sse
            Whole
          end

          getter kind : Kind
          getter sse : InteractionSseEvent?
          getter whole : Interaction?

          def initialize(@kind : Kind, @sse : InteractionSseEvent? = nil, @whole : Interaction? = nil)
          end

          def self.sse(event : InteractionSseEvent) : self
            new(Kind::Sse, sse: event)
          end

          def self.whole(interaction : Interaction) : self
            new(Kind::Whole, whole: interaction)
          end
        end
      end
    end
  end
end
