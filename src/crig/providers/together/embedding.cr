module Crig
  module Providers
    module Together
      # Together AI's embedding model identifiers (upstream
      # `providers/together/embedding.rs`, v0.44). The vectors themselves come
      # back through the shared OpenAI-compatible embedding wire.
      BGE_BASE_EN_V1_5                = "BAAI/bge-base-en-v1.5"
      BGE_LARGE_EN_V1_5               = "BAAI/bge-large-en-v1.5"
      BERT_BASE_UNCASED               = "bert-base-uncased"
      M2_BERT_2K_RETRIEVAL_ENCODER_V1 = "hazyresearch/M2-BERT-2k-Retrieval-Encoder-V1"
      M2_BERT_80M_32K_RETRIEVAL       = "togethercomputer/m2-bert-80M-32k-retrieval"
      M2_BERT_80M_2K_RETRIEVAL        = "togethercomputer/m2-bert-80M-2k-retrieval"
      M2_BERT_80M_8K_RETRIEVAL        = "togethercomputer/m2-bert-80M-8k-retrieval"
      SENTENCE_BERT                   = "sentence-transformers/msmarco-bert-base-dot-v5"
      UAE_LARGE_V1                    = "WhereIsAI/UAE-Large-V1"

      # Together's public embedding model: the shared OpenAI-compatible
      # embedding wire on the client's transport. The reply's vectors are paired
      # with the texts that were sent, and its usage comes from the reply's own
      # counters.

    end
  end
end
