module Crig::Providers::Ollama
  # Builder for a daemon address and optional bearer credential.
  struct ClientBuilder
    def initialize(@api_key : Crig::Wire::Secret = Crig::Wire::Secret.new, @base_url = OLLAMA_API_BASE_URL)
    end

    def api_key(key : String | Crig::Wire::Secret) : self
      self.class.new(key.is_a?(Crig::Wire::Secret) ? key : Crig::Wire::Secret.from(key), @base_url)
    end

    def base_url(url : String) : self
      self.class.new(@api_key, url)
    end

    def build : Client
      Client.from_config(OllamaConfig.new(@base_url, @api_key))
    end
  end
end
