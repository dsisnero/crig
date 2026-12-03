require "../../../support/gemini_native"
require "../../../spec_helper"

describe Crig::Providers::Gemini do
  it "exposes the new preview model constants" do
    Crig::Providers::Gemini::GEMINI_3_FLASH_PREVIEW.should eq("gemini-3-flash-preview")
    Crig::Providers::Gemini::GEMINI_3_1_FLASH_LITE_PREVIEW.should eq("gemini-3.1-flash-lite-preview")
  end

  it "maps portable thinking levels on the native preview model" do
    [Crig::Completion::Options::Effort::Low, Crig::Completion::Options::Effort::Medium, Crig::Completion::Options::Effort::High].each do |effort|
      options = Crig::Completion::Options::GenerationOptions.new.reasoning(effort)
      GeminiNative.sent(GeminiNative.request(options))["generationConfig"]["thinkingConfig"]["thinkingLevel"].as_s.should eq(effort.to_wire)
    end
  end
end
