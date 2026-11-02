module Crig
  module Providers
    module OpenAI
      module Wire
        # Which completion endpoint a configuration serves (upstream
        # `providers::openai::wire::Route`, #2538).
        enum Route
          # `POST /chat/completions`: the one endpoint every dialect serves.
          Chat
          # `POST /responses`: the flagship of OpenAI, xAI and ChatGPT.
          Responses

          def to_json(json : JSON::Builder) : Nil
            json.string(to_s)
          end

          # The route a stored configuration names, or nil when this build
          # does not model it.
          def self.parse?(name : String) : self?
            case name
            when "Chat"      then Chat
            when "Responses" then Responses
            end
          end
        end
      end
    end
  end
end
