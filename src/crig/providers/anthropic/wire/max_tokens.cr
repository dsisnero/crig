module Crig
  module Providers
    module Anthropic
      module Wire
        # Where a Messages-format dialect's `max_tokens` default comes from
        # (upstream `wire::MaxTokens`, #2548). Anthropic publishes per-model
        # output limits; a gateway documents one ceiling for every model.
        #
        # An enum carries no payload in Crystal, so the fixed variant's ceiling
        # lives beside the kind.
        struct MaxTokens
          # Which rule a dialect follows.
          enum Kind
            # Anthropic's published per-model output limits.
            ByModel
            # One ceiling for every model, which is all a gateway documents.
            Fixed
          end

          getter kind : Kind
          # The fixed ceiling, when `kind` is `Fixed`.
          getter tokens : Int32?

          def initialize(@kind : Kind, @tokens : Int32? = nil)
          end

          # Anthropic's per-model rule.
          def self.by_model : self
            new(Kind::ByModel)
          end

          # One ceiling for every model.
          def self.fixed(tokens : Int32) : self
            new(Kind::Fixed, tokens)
          end

          def fixed? : Bool
            @kind.fixed?
          end
        end
      end
    end
  end
end
