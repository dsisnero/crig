module Crig
  module Completion
    module Options
      # Why a provider's typed options cannot be stored (upstream
      # `completion::provider_options::OptionsError`, v0.44 #2750).
      class OptionsError < Exception
        enum Kind
          # The options are not an object whose every value is an object.
          NotSections
        end

        getter kind : Kind
        # The provider key.
        getter provider : String

        private def initialize(@kind : Kind, @provider : String, message : String)
          super(message)
        end

        def self.not_sections(provider : String) : self
          new(
            Kind::NotSections,
            provider,
            "#{provider} options must serialize to an object of sections, each an object",
          )
        end
      end
    end
  end
end
