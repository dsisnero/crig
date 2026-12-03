require "http/client"
require "./ollama/config"

module Crig::Providers::Ollama
  OLLAMA_API_BASE_URL = "http://localhost:11434"

  # The provider name every Ollama descriptor and response reports
  # (upstream `providers/ollama.rs::PROVIDER_NAME`).
  PROVIDER_NAME = "ollama"

  ALL_MINILM        = "all-minilm"
  NOMIC_EMBED_TEXT  = "nomic-embed-text"
  MXBAI_EMBED_LARGE = "mxbai-embed-large"
  BGE_M3            = "bge-m3"
  EMBEDDINGGEMMA    = "embeddinggemma"
  QWEN3_EMBEDDING   = "qwen3-embedding"

  LLAMA3_2         = "llama3.2"
  LLAMA3_1         = "llama3.1"
  LLAMA3_3         = "llama3.3"
  LLAMA4           = "llama4"
  LLAVA            = "llava"
  MISTRAL          = "mistral"
  MISTRAL_SMALL3_2 = "mistral-small3.2"
  GEMMA3           = "gemma3"
  GEMMA4           = "gemma4"
  QWEN3            = "qwen3"
  QWEN3_5          = "qwen3.5"
  QWEN3_6          = "qwen3.6"
  QWEN3_8          = "qwen3.8"
  QWEN3_CODER      = "qwen3-coder"
  DEEPSEEK_R1      = "deepseek-r1"
  DEEPSEEK_V3_1    = "deepseek-v3.1"
  GPT_OSS          = "gpt-oss"
  PHI4             = "phi4"

  def self.model_dimensions_from_identifier(identifier : String) : Int32?
    case identifier
    when ALL_MINILM        then 384
    when NOMIC_EMBED_TEXT  then 768
    when MXBAI_EMBED_LARGE then 1024
    when BGE_M3            then 1024
    when EMBEDDINGGEMMA    then 768
    end
  end
end

require "./ollama/api_error_response"
require "./ollama/api_response"
require "./ollama/embedding_response"
require "./ollama/client_builder"
require "./ollama/client"
require "./ollama/embedding_model"
require "./ollama/chat_model"
require "./ollama/ollama_model_lister"
require "./ollama/wire/chat"
require "./ollama/wire/embeddings"
require "./ollama/wire/models"
