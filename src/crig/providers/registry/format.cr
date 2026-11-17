require "json"

module Crig
  module Providers
    module Registry
      # A protocol family this build speaks (upstream
      # `providers::registry::Format`, #2538): the grammar a provider's
      # requests are shaped by, which is not the same thing as the endpoint
      # route an OpenAI-shaped provider serves.
      enum Format
        # OpenAI's grammar: Chat Completions and the Responses endpoint.
        OpenAi
        # Anthropic's Messages grammar.
        Anthropic
        # Gemini's GenerateContent grammar.
        Gemini

        # The family's own spelling, which is also how a stored configuration
        # tags itself.
        def as_str : String
          case self
          in OpenAi    then "openai"
          in Anthropic then "anthropic"
          in Gemini    then "gemini"
          end
        end

        # The family `name` spells, or nil when this build does not know it.
        def self.named(name : String) : self?
          case name
          when "openai"    then OpenAi
          when "anthropic" then Anthropic
          when "gemini"    then Gemini
          end
        end

        # Every family name, in declaration order, for an error message.
        def self.names : String
          ["openai", "anthropic", "gemini"].join(", ")
        end

        def to_json(json : JSON::Builder) : Nil
          json.string(as_str)
        end

        def self.new(pull : JSON::PullParser) : self
          name = pull.read_string
          line, column = pull.location
          named(name) || raise JSON::ParseException.new(
            "`#{name}` is not a protocol family (#{names})", line, column
          )
        end
      end
    end
  end
end
