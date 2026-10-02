module Crig::Providers::Venice
  struct VeniceParametersEcho
    getter parameters : VeniceParameters
    getter enable_e2ee : Bool?
    getter web_search_citations : Array(WebSearchCitation)

    def initialize(@parameters : VeniceParameters = VeniceParameters.new, @enable_e2ee : Bool? = nil, @web_search_citations : Array(WebSearchCitation) = [] of WebSearchCitation)
    end

    def self.from_json_value(value : JSON::Any) : self
      hash = value.as_h
      parameters = VeniceParameters.new(
        character_slug: hash["character_slug"]?.try(&.as_s?),
        strip_thinking_response: hash["strip_thinking_response"]?.try(&.as_bool?),
        disable_thinking: hash["disable_thinking"]?.try(&.as_bool?),
        enable_web_search: hash["enable_web_search"]?.try(&.as_s?).try { |mode| WebSearchMode.parse(mode) },
        enable_web_scraping: hash["enable_web_scraping"]?.try(&.as_bool?),
        enable_x_search: hash["enable_x_search"]?.try(&.as_bool?),
        enable_web_citations: hash["enable_web_citations"]?.try(&.as_bool?),
        include_search_results_in_stream: hash["include_search_results_in_stream"]?.try(&.as_bool?),
        return_search_results_as_documents: hash["return_search_results_as_documents"]?.try(&.as_bool?),
        include_venice_system_prompt: hash["include_venice_system_prompt"]?.try(&.as_bool?),
        prompt_cache_key: hash["prompt_cache_key"]?.try(&.as_s?),
      )
      citations = hash["web_search_citations"]?.try(&.as_a?).try(&.map { |citation| WebSearchCitation.from_json_value(citation) }) || [] of WebSearchCitation
      new(parameters, hash["enable_e2ee"]?.try(&.as_bool?), citations)
    end
  end
end
