module Crig::Providers::Anthropic
  # Shared configured Messages client used by vendor constructors.
  struct Client
    @vendor_config : AnthropicConfig? = nil

    def initialize(config : AnthropicConfig)
      @vendor_config = config
      @api_key = AnthropicKey.new(config.api_key)
      @base_url = config.base_url
      @anthropic_version = config.version
      @anthropic_betas = config.betas.dup
      @http_client = nil
    end

    def completion(model : String)
      Crig::Driver::Model.new(config.completion(model), native_transport)
    end

    def list_models : Crig::ModelList
      Crig::Driver::Model.new(config.models, native_transport).list
    end

    private def native_transport
      Crig::Driver::HttpTransport.new(Crig::HttpClient::Native.new(Crig::HttpClient.origin(@base_url)))
    end
  end
end
