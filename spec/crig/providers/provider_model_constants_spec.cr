require "../../spec_helper"

# Groq and Moonshot retired their older chat catalogues; the constants follow
# the current libraries (upstream #2530, rig#2424/#2459/#2465).
describe "refreshed provider model constants (upstream #2530)" do
  it "exposes the current Groq chat and transcription catalogue" do
    Crig::Providers::Groq::LLAMA_3_1_8B_INSTANT.should eq("llama-3.1-8b-instant")
    Crig::Providers::Groq::LLAMA_3_3_70B_VERSATILE.should eq("llama-3.3-70b-versatile")
    Crig::Providers::Groq::GPT_OSS_120B.should eq("openai/gpt-oss-120b")
    Crig::Providers::Groq::GPT_OSS_20B.should eq("openai/gpt-oss-20b")
    Crig::Providers::Groq::GPT_OSS_SAFEGUARD_20B.should eq("openai/gpt-oss-safeguard-20b")
    Crig::Providers::Groq::QWEN3_8_27B.should eq("qwen/qwen3.8-27b")
    Crig::Providers::Groq::MINIMAX_M2_7.should eq("minimaxai/minimax-m2.7")
    Crig::Providers::Groq::WHISPER_LARGE_V3.should eq("whisper-large-v3")
    Crig::Providers::Groq::WHISPER_LARGE_V3_TURBO.should eq("whisper-large-v3-turbo")
  end

  it "exposes the current Moonshot Kimi catalogue" do
    Crig::Providers::Moonshot::KIMI_K3.should eq("kimi-k3")
    Crig::Providers::Moonshot::KIMI_K2_7_CODE.should eq("kimi-k2.7-code")
    Crig::Providers::Moonshot::KIMI_K2_7_CODE_HIGHSPEED.should eq("kimi-k2.7-code-highspeed")
    Crig::Providers::Moonshot::KIMI_K2_6.should eq("kimi-k2.6")
  end
end
