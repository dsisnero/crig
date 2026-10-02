module Crig::Providers::Venice
  struct VeniceParameters
    getter character_slug : String?
    getter strip_thinking_response : Bool?
    getter disable_thinking : Bool?
    getter enable_web_search : WebSearchMode?
    getter enable_web_scraping : Bool?
    getter enable_x_search : Bool?
    getter enable_web_citations : Bool?
    getter include_search_results_in_stream : Bool?
    getter return_search_results_as_documents : Bool?
    getter include_venice_system_prompt : Bool?
    getter prompt_cache_key : String?

    def initialize(
      @character_slug : String? = nil, @strip_thinking_response : Bool? = nil,
      @disable_thinking : Bool? = nil, @enable_web_search : WebSearchMode? = nil,
      @enable_web_scraping : Bool? = nil, @enable_x_search : Bool? = nil,
      @enable_web_citations : Bool? = nil, @include_search_results_in_stream : Bool? = nil,
      @return_search_results_as_documents : Bool? = nil,
      @include_venice_system_prompt : Bool? = nil, @prompt_cache_key : String? = nil,
    )
    end

    def character_slug(value : String) : self
      copy(character_slug: value)
    end

    def strip_thinking_response(value : Bool) : self
      copy(strip_thinking_response: value)
    end

    def disable_thinking(value : Bool) : self
      copy(disable_thinking: value)
    end

    def enable_web_search(value : WebSearchMode) : self
      copy(enable_web_search: value)
    end

    def enable_web_scraping(value : Bool) : self
      copy(enable_web_scraping: value)
    end

    def enable_x_search(value : Bool) : self
      copy(enable_x_search: value)
    end

    def enable_web_citations(value : Bool) : self
      copy(enable_web_citations: value)
    end

    def include_search_results_in_stream(value : Bool) : self
      copy(include_search_results_in_stream: value)
    end

    def return_search_results_as_documents(value : Bool) : self
      copy(return_search_results_as_documents: value)
    end

    def include_venice_system_prompt(value : Bool) : self
      copy(include_venice_system_prompt: value)
    end

    def prompt_cache_key(value : String) : self
      copy(prompt_cache_key: value)
    end

    def to_json_value : JSON::Any
      Crig::Providers::OpenAI.build_json_any do |json|
        json.object do
          json.field "character_slug", @character_slug unless @character_slug.nil?
          json.field "strip_thinking_response", @strip_thinking_response unless @strip_thinking_response.nil?
          json.field "disable_thinking", @disable_thinking unless @disable_thinking.nil?
          json.field "enable_web_search", @enable_web_search.try(&.to_wire) unless @enable_web_search.nil?
          json.field "enable_web_scraping", @enable_web_scraping unless @enable_web_scraping.nil?
          json.field "enable_x_search", @enable_x_search unless @enable_x_search.nil?
          json.field "enable_web_citations", @enable_web_citations unless @enable_web_citations.nil?
          json.field "include_search_results_in_stream", @include_search_results_in_stream unless @include_search_results_in_stream.nil?
          json.field "return_search_results_as_documents", @return_search_results_as_documents unless @return_search_results_as_documents.nil?
          json.field "include_venice_system_prompt", @include_venice_system_prompt unless @include_venice_system_prompt.nil?
          json.field "prompt_cache_key", @prompt_cache_key unless @prompt_cache_key.nil?
        end
      end
    end

    def into_additional_params : JSON::Any
      JSON.parse(%({"venice_parameters":#{to_json_value.to_json}}))
    end

    private def copy(
      character_slug : String? = @character_slug, strip_thinking_response : Bool? = @strip_thinking_response,
      disable_thinking : Bool? = @disable_thinking, enable_web_search : WebSearchMode? = @enable_web_search,
      enable_web_scraping : Bool? = @enable_web_scraping, enable_x_search : Bool? = @enable_x_search,
      enable_web_citations : Bool? = @enable_web_citations, include_search_results_in_stream : Bool? = @include_search_results_in_stream,
      return_search_results_as_documents : Bool? = @return_search_results_as_documents,
      include_venice_system_prompt : Bool? = @include_venice_system_prompt, prompt_cache_key : String? = @prompt_cache_key,
    ) : self
      self.class.new(character_slug, strip_thinking_response, disable_thinking, enable_web_search, enable_web_scraping, enable_x_search, enable_web_citations, include_search_results_in_stream, return_search_results_as_documents, include_venice_system_prompt, prompt_cache_key)
    end
  end
end
