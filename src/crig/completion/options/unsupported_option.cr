module Crig
  module Completion
    module Options
      # An option the wire or model cannot honour (upstream `UnsupportedOption`,
      # v0.44 #2750), carried by
      # `ProviderError::UnsupportedOption`. Its message is upstream's, so a
      # refusal names the option, the provider, the model and the reason.
      struct UnsupportedOption
        # The `GenerationOptions` field name (`"reasoning"`), a provider option's
        # `"<provider>.<section>.<field>"`, or the body key a model's catalog
        # entry refuses (`"temperature"`, `"tools"`).
        getter option : String
        # The provider that refused it.
        getter provider : String
        # The model the request resolved to.
        getter model : String
        # Why it cannot be honoured.
        getter reason : String

        def initialize(@option : String, @provider : String, @model : String, @reason : String)
        end

        # The sentence a refusal states (upstream's `Display`).
        def message : String
          "`#{@option}` is not supported by #{@provider} model `#{@model}`: #{@reason}"
        end

        def to_s(io : IO) : Nil
          io << message
        end
      end
    end
  end
end
