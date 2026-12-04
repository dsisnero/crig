require "json"

module Crig::Providers::Gemini::Interactions
  # Raw fields keep unknown content and unexpected provider types decodable.
  struct InteractionsEvent
    enum Kind
      Sse
      Whole
    end

    getter kind : Kind
    getter fields : JSON::Any

    def initialize(@kind : Kind, @fields : JSON::Any)
    end
  end
end
