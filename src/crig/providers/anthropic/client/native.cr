require "../bound_http_client"

module Crig::Providers::Anthropic
  # Shared configured Messages client used by vendor constructors.
  struct Client
    @vendor_config : AnthropicConfig? = nil
    @bound_http_client : BoundHttpClient? = nil

    def initialize(config : AnthropicConfig)
      @vendor_config = config
      @api_key = AnthropicKey.new(config.api_key)
      @base_url = config.base_url
      @anthropic_version = config.version
      @anthropic_betas = config.betas.dup
      @http_client = nil
    end

    def completion(model : String)
      Crig::Driver::Model.new(config.completion(model), messages_transport)
    end

    def list_models : Crig::ModelList
      Crig::Driver::Model.new(config.models, messages_transport).list
    end

    def messages_transport
      client = case custom = @http_client
               when WrappedTransport then custom
               when HTTP::Client     then WrappedTransport.wrap(@bound_http_client || BoundHttpClient.new(custom))
               else                       WrappedTransport.wrap(Crig::HttpClient::Native.new(Crig::HttpClient.origin(@base_url)))
               end
      Crig::Driver::HttpTransport.new(client)
    end
  end
end
