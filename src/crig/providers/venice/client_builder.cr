module Crig::Providers::Venice
  struct ClientBuilder
    getter api_key : String?
    getter base_url : String

    def initialize(@api_key : String? = nil, @base_url : String = VENICE_API_BASE_URL)
    end

    def api_key(value : String) : self
      self.class.new(value, @base_url)
    end

    def base_url(value : String) : self
      self.class.new(@api_key, value)
    end

    def build : Client
      Client.new((@api_key || raise("VENICE_API_KEY not set")), @base_url)
    end
  end
end
