module Crig::Providers::Ollama
  struct EmbeddingResponse
    include JSON::Serializable

    getter model : String
    getter embeddings : Array(Array(Float64))
    getter total_duration : Int64?
    getter load_duration : Int64?
    getter prompt_eval_count : Int64?

    def initialize(
      @model : String,
      @embeddings : Array(Array(Float64)),
      @total_duration : Int64? = nil,
      @load_duration : Int64? = nil,
      @prompt_eval_count : Int64? = nil,
    )
    end
  end
end
