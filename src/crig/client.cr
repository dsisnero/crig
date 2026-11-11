require "./wasm_compat"
require "./audio_generation"
require "./agent"
require "./completion"
require "./embeddings"
require "./extractor"
require "./model"
require "./streaming"
require "./client/base"

require "./client/audio_generation"
require "./client/builder"
require "./client/completion"
require "./client/embeddings"
require "./client/model_listing"
require "./client/verify"

module Crig
  module Client
  end

  alias AudioGenerationClient = Client::AudioGenerationClient
  alias AudioGenerationClientDyn = Client::AudioGenerationClientDyn
  alias AudioGenerationModelHandle = Client::AudioGenerationModelHandle
  alias AnyClient = Client::AnyClient
  alias CompletionClient = Client::CompletionClient
  alias CompletionClientDyn = Client::CompletionClientDyn
  alias CompletionModelHandle = ModelHandle
  alias DefaultProviders = Client::DefaultProviders
  alias DynClientBuilder = Client::DynClientBuilder
  alias DynClientBuilderError = Client::DynClientBuilderError
  alias EmbeddingsClient = Client::EmbeddingsClient
  alias EmbeddingsClientDyn = Client::EmbeddingsClientDyn
  alias FinalCompletionResponse = Client::FinalCompletionResponse
  alias ModelLister = Client::ModelLister
  alias ModelListingClient = Client::ModelListingClient
  alias ProviderFactory = Client::ProviderFactory
  alias VerifyClient = Client::VerifyClient
  alias VerifyClientDyn = Client::VerifyClientDyn
end
