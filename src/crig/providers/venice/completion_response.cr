module Crig::Providers::Venice
  struct CompletionResponse
    getter openai : Crig::Providers::OpenAI::Chat::CompletionResponse
    getter venice_parameters : VeniceParametersEcho?
    getter cost : Cost?

    def initialize(@openai : Crig::Providers::OpenAI::Chat::CompletionResponse, @venice_parameters : VeniceParametersEcho? = nil, @cost : Cost? = nil)
    end

    def self.from_json_value(value : JSON::Any) : self
      new(
        Crig::Providers::OpenAI::Chat::CompletionResponse.from_json_value(value),
        value["venice_parameters"]?.try { |params| VeniceParametersEcho.from_json_value(params) },
        value["cost"]?.try { |cost| Cost.from_json_value(cost) },
      )
    end

    def web_search_citations : Array(WebSearchCitation)
      @venice_parameters.try(&.web_search_citations) || [] of WebSearchCitation
    end
  end
end
