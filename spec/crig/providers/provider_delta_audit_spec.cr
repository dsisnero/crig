require "../../spec_helper"

# The four Phase 9 provider deltas' public model tables, audited against the
# pinned upstream tree (upstream #2548). Their modules are identifiers only —
# the wires they serve ride shared machinery (`ChatWire`, `Wire::Embeddings`,
# the OpenAI-family dialect table) — so the delta that remains to port is
# exactly this surface: a missing or renamed identifier is what a provider's
# catalogue drift looks like. Mistral's `MAX_DOCUMENTS` is its embedding batch
# cap, the one non-identifier in the set.
#
# Values copied from `vendor/rig/crates/rig-core/src/providers/`:
# `doubleword.rs`, `mistral/{completion,embedding,transcription}.rs`,
# `venice/{audio_generation,completion,embedding,image_generation,mod,transcription}.rs`
# and `huggingface.rs`.
describe "the Phase 9 providers' model tables (upstream #2548)" do
  it "exposes Doubleword's catalogue" do
    Crig::Providers::Doubleword::QWEN3_5_4B.should eq("Qwen/Qwen3.5-4B")
    Crig::Providers::Doubleword::QWEN3_5_9B.should eq("Qwen/Qwen3.5-9B")
    Crig::Providers::Doubleword::QWEN3_5_397B_A17B.should eq("Qwen/Qwen3.5-397B-A17B-FP8")
    Crig::Providers::Doubleword::QWEN3_6_35B_A3B.should eq("Qwen/Qwen3.6-35B-A3B-FP8")
    Crig::Providers::Doubleword::GPT_OSS_20B.should eq("openai/gpt-oss-20b")
    Crig::Providers::Doubleword::GPT_OSS_120B.should eq("openai/gpt-oss-120b")
    Crig::Providers::Doubleword::DEEPSEEK_V4_PRO.should eq("deepseek-ai/DeepSeek-V4-Pro")
    Crig::Providers::Doubleword::DEEPSEEK_V4_FLASH.should eq("deepseek-ai/DeepSeek-V4-Flash")
    Crig::Providers::Doubleword::KIMI_K2_6.should eq("moonshotai/Kimi-K2.6")
    Crig::Providers::Doubleword::GLM_5_2.should eq("zai-org/GLM-5.2-FP8")
    Crig::Providers::Doubleword::QWEN3_VL_30B.should eq("Qwen/Qwen3-VL-30B-A3B-Instruct-FP8")
    Crig::Providers::Doubleword::QWEN3_VL_235B.should eq("Qwen/Qwen3-VL-235B-A22B-Instruct-FP8")
    Crig::Providers::Doubleword::QWEN3_EMBEDDING_8B.should eq("Qwen/Qwen3-Embedding-8B")
  end

  it "exposes Mistral's completion, embedding and transcription catalogue" do
    Crig::Providers::Mistral::CODESTRAL.should eq("codestral-latest")
    Crig::Providers::Mistral::MISTRAL_LARGE.should eq("mistral-large-latest")
    Crig::Providers::Mistral::MINISTRAL_3B.should eq("ministral-3b-latest")
    Crig::Providers::Mistral::MINISTRAL_8B.should eq("ministral-8b-latest")
    Crig::Providers::Mistral::MISTRAL_SMALL.should eq("mistral-small-latest")

    Crig::Providers::Mistral::MISTRAL_EMBED.should eq("mistral-embed")
    Crig::Providers::Mistral::CODESTRAL_EMBED.should eq("codestral-embed")
    # The embedding batch cap, which no wire spells.
    Crig::Providers::Mistral::MAX_DOCUMENTS.should eq(256)

    Crig::Providers::Mistral::VOXTRAL_MINI.should eq("voxtral-mini-latest")
    Crig::Providers::Mistral::VOXTRAL_SMALL.should eq("voxtral-small-latest")
  end

  it "exposes Venice's completion, embedding, image, audio and transcription catalogue" do
    [
      {Crig::Providers::Venice::GLM_4_7, "zai-org-glm-4.7"},
      {Crig::Providers::Venice::GLM_5_2, "zai-org-glm-5-2"},
      {Crig::Providers::Venice::QWEN3_5_9B, "qwen3-5-9b"},
      {Crig::Providers::Venice::QWEN3_5_397B_A17B, "qwen3-5-397b-a17b"},
      {Crig::Providers::Venice::QWEN3_235B_A22B_THINKING, "qwen3-235b-a22b-thinking-2507"},
      {Crig::Providers::Venice::QWEN3_VL_235B_A22B, "qwen3-vl-235b-a22b"},
      {Crig::Providers::Venice::QWEN3_CODER_480B, "qwen3-coder-480b-a35b-instruct-turbo"},
      {Crig::Providers::Venice::VENICE_UNCENSORED_1_2, "venice-uncensored-1-2"},
      {Crig::Providers::Venice::GEMINI_3_6_FLASH, "gemini-3-6-flash"},
      {Crig::Providers::Venice::GROK_4_6, "grok-4-6"},
      {Crig::Providers::Venice::MISTRAL_SMALL_2603, "mistral-small-2603"},
      {Crig::Providers::Venice::MISTRAL_SMALL_3_2_24B, "mistral-small-3-2-24b-instruct"},
      {Crig::Providers::Venice::TEXT_EMBEDDING_BGE_M3, "text-embedding-bge-m3"},
      {Crig::Providers::Venice::TEXT_EMBEDDING_BGE_EN_ICL, "text-embedding-bge-en-icl"},
      {Crig::Providers::Venice::TEXT_EMBEDDING_QWEN3_8B, "text-embedding-qwen3-8b"},
      {Crig::Providers::Venice::TEXT_EMBEDDING_QWEN3_0_6B, "text-embedding-qwen3-0-6b"},
      {Crig::Providers::Venice::TEXT_EMBEDDING_MULTILINGUAL_E5_LARGE_INSTRUCT, "text-embedding-multilingual-e5-large-instruct"},
      {Crig::Providers::Venice::VENICE_SD35, "venice-sd35"},
      {Crig::Providers::Venice::Z_IMAGE_TURBO, "z-image-turbo"},
      {Crig::Providers::Venice::QWEN_IMAGE, "qwen-image"},
      {Crig::Providers::Venice::FLUX_2_PRO, "flux-2-pro"},
      {Crig::Providers::Venice::HUNYUAN_IMAGE_V3, "hunyuan-image-v3"},
      {Crig::Providers::Venice::TTS_KOKORO, "tts-kokoro"},
      {Crig::Providers::Venice::TTS_XAI_V1, "tts-xai-v1"},
      {Crig::Providers::Venice::TTS_ELEVENLABS_TURBO_V2_5, "tts-elevenlabs-turbo-v2-5"},
      {Crig::Providers::Venice::TTS_INWORLD_1_5_MAX, "tts-inworld-1-5-max"},
      {Crig::Providers::Venice::WHISPER_LARGE_V3, "openai/whisper-large-v3"},
      {Crig::Providers::Venice::PARAKEET_TDT_0_6B_V3, "nvidia/parakeet-tdt-0.6b-v3"},
      {Crig::Providers::Venice::SCRIBE_V2, "elevenlabs/scribe-v2"},
      {Crig::Providers::Venice::WIZPER, "fal-ai/wizper"},
    ].each do |(actual, expected)|
      actual.should eq(expected)
    end

    Crig::Providers::Venice::VENICE_API_BASE_URL.should eq("https://api.venice.ai/api/v1")
  end

  it "exposes Hugging Face's routed catalogue" do
    [
      {Crig::Providers::HuggingFace::GEMMA_2, "google/gemma-2-2b-it"},
      {Crig::Providers::HuggingFace::META_LLAMA_3_1, "meta-llama/Meta-Llama-3.1-8B-Instruct"},
      {Crig::Providers::HuggingFace::SMALLTHINKER_PREVIEW, "PowerInfer/SmallThinker-3B-Preview"},
      {Crig::Providers::HuggingFace::QWEN2_5, "Qwen/Qwen2.5-7B-Instruct"},
      {Crig::Providers::HuggingFace::QWEN2_5_CODER, "Qwen/Qwen2.5-Coder-32B-Instruct"},
      {Crig::Providers::HuggingFace::QWEN2_VL, "Qwen/Qwen2-VL-7B-Instruct"},
      {Crig::Providers::HuggingFace::QWEN_QVQ_PREVIEW, "Qwen/QVQ-72B-Preview"},
      {Crig::Providers::HuggingFace::WHISPER_LARGE_V3, "openai/whisper-large-v3"},
      {Crig::Providers::HuggingFace::WHISPER_LARGE_V3_TURBO, "openai/whisper-large-v3-turbo"},
      {Crig::Providers::HuggingFace::WHISPER_SMALL, "openai/whisper-small"},
      # Upstream's image-generation module, named as the model cards spell them.
      {Crig::Providers::HuggingFace::Flux1, "black-forest-labs/FLUX.1-dev"},
      {Crig::Providers::HuggingFace::Kolors, "Kwai-Kolors/Kolors"},
      {Crig::Providers::HuggingFace::StableDiffusion3, "stabilityai/stable-diffusion-3-medium-diffusers"},
    ].each do |(actual, expected)|
      actual.should eq(expected)
    end
  end
end
