module Crig::Providers::OpenAI
  # The shared OpenAI client on a configured dialect. Vendor constructors return
  # this client rather than maintaining provider-specific request/reply stacks.
  struct CompletionsClient
    @vendor_config : OpenAIConfig? = nil

    def initialize(config : OpenAIConfig)
      @vendor_config = config
      @api_key = Crig::BearerAuth.new(config.api_key.expose)
      @base_url = config.base_url
    end

    def completion(model : String)
      Crig::Driver::Model.new(config.completion(model), native_transport)
    end

    def chat(model : String)
      Crig::Driver::Model.new(config.chat(model), native_transport)
    end

    def responses(model : String)
      Crig::Driver::Model.new(config.responses(model), native_transport)
    end

    def transcription(model : String)
      Crig::Driver::Model.new(config.transcription(model), native_transport)
    end

    def image_generation(model : String)
      Crig::Driver::Model.new(config.image_generation(model), native_transport)
    end

    def embedding(model : String, ndims : Int32? = nil)
      Crig::Driver::Model.new(config.embedding(model, ndims), native_transport)
    end

    def rerank(model : String)
      Crig::Driver::Model.new(config.rerank(model), native_transport)
    end

    def verify : Nil
      Crig::Driver::Model.new(config.verify, native_transport).verify
    end

    def list_models : Crig::ModelList
      Crig::Driver::Model.new(config.models, native_transport).list
    end

    private def native_transport
      Crig::Driver::HttpTransport.new(Crig::HttpClient::Native.new(Crig::HttpClient.origin(@base_url)))
    end
  end
end
