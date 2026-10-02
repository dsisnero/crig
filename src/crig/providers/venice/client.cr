module Crig::Providers::Venice
  struct Client
    include Crig::CompletionClient(Crig::Providers::OpenAI::CompletionModel)
    include Crig::EmbeddingsClient(Crig::Providers::OpenAI::EmbeddingModel)
    include Crig::ImageGenerationClient(ImageGenerationModel)
    include Crig::AudioGenerationClient(AudioGenerationModel)
    include Crig::TranscriptionClient(Crig::Providers::OpenAI::TranscriptionModel)
    include Crig::Client::ModelListingClient

    getter api_key : String
    getter base_url : String

    def initialize(@api_key : String, @base_url : String = VENICE_API_BASE_URL)
    end

    def self.builder : ClientBuilder
      ClientBuilder.new
    end

    def self.from_env : self
      new((ENV["VENICE_API_KEY"]? || raise("VENICE_API_KEY not set")), ENV["VENICE_BASE_URL"]? || VENICE_API_BASE_URL)
    end

    def build_uri(path : String) : String
      "#{@base_url.rstrip('/')}/#{path.lstrip('/')}"
    end

    def post_json(path : String, body : String) : HTTP::Client::Response
      HTTP::Client.exec("POST", build_uri(path), headers: HTTP::Headers{"Authorization" => "Bearer #{@api_key}", "Content-Type" => "application/json", "Accept" => "application/json"}, body: body)
    end

    def completion_model(model : String) : Crig::Providers::OpenAI::CompletionModel
      Crig::Providers::OpenAI::CompletionModel.new(Crig::Providers::OpenAI::CompletionsClient.new(@api_key, @base_url), model)
    end

    def embedding_model(model : String) : Crig::Providers::OpenAI::EmbeddingModel
      Crig::Providers::OpenAI::EmbeddingModel.make(Crig::Providers::OpenAI::Client.new(@api_key, @base_url), model, nil)
    end

    def embedding_model_with_ndims(model : String, ndims : Int32) : Crig::Providers::OpenAI::EmbeddingModel
      Crig::Providers::OpenAI::EmbeddingModel.make(Crig::Providers::OpenAI::Client.new(@api_key, @base_url), model, ndims)
    end

    def image_generation_model(model : String) : ImageGenerationModel
      ImageGenerationModel.new(self, model)
    end

    def audio_generation_model(model : String) : AudioGenerationModel
      AudioGenerationModel.new(self, model)
    end

    def transcription_model(model : String) : Crig::Providers::OpenAI::TranscriptionModel
      Crig::Providers::OpenAI::TranscriptionModel.new(Crig::Providers::OpenAI::Client.new(@api_key, @base_url), model)
    end

    def list_models : Crig::ModelList
      VeniceModelLister.new(self).list_all
    end
  end
end
