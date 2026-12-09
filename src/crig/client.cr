require "./wasm_compat"
require "./agent"
require "./completion"
require "./embeddings"
require "./extractor"
require "./model"
require "./streaming"
require "./client/base"

require "./client/builder"
require "./client/completion"
require "./client/embeddings"
require "./client/model_listing"
require "./client/verify"
require "./client/cached_content"

module Crig
  module Client
  end

  alias AnyClient = Client::AnyClient
  alias CompletionClient = Client::CompletionClient
  alias CompletionClientDyn = Client::CompletionClientDyn
  alias CompletionModelHandle = ModelHandle
  alias DefaultProviders = Client::DefaultProviders
  alias DynClientBuilder = Client::DynClientBuilder
  alias DynClientBuilderError = Client::DynClientBuilderError
  alias EmbeddingsClientDyn = Client::EmbeddingsClientDyn
  alias ErasedEmbeddingModel = Client::ErasedEmbeddingModel
  alias FinalCompletionResponse = Client::FinalCompletionResponse
  alias ModelLister = Client::ModelLister
  alias ModelListingClient = Client::ModelListingClient
  alias ProviderFactory = Client::ProviderFactory
  alias VerifyClient = Client::VerifyClient
  alias VerifyClientDyn = Client::VerifyClientDyn
end
