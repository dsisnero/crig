module Crig
  module Providers
    module HuggingFace
      GEMMA_2              = "google/gemma-2-2b-it"
      META_LLAMA_3_1       = "meta-llama/Meta-Llama-3.1-8B-Instruct"
      SMALLTHINKER_PREVIEW = "PowerInfer/SmallThinker-3B-Preview"
      QWEN2_5              = "Qwen/Qwen2.5-7B-Instruct"
      QWEN2_5_CODER        = "Qwen/Qwen2.5-Coder-32B-Instruct"
      QWEN2_VL             = "Qwen/Qwen2-VL-7B-Instruct"
      QWEN_QVQ_PREVIEW     = "Qwen/QVQ-72B-Preview"

      # Transcription model identifiers (upstream `huggingface.rs`).
      WHISPER_LARGE_V3       = "openai/whisper-large-v3"
      WHISPER_LARGE_V3_TURBO = "openai/whisper-large-v3-turbo"
      WHISPER_SMALL          = "openai/whisper-small"
    end
  end
end
