require "../../../spec_helper"

describe Crig::Providers::Gemini::UsageMetadata do
  it "deserializes proto3 usage defaults omitted by Gemini" do
    usage = Crig::Providers::Gemini::UsageMetadata.from_json(%({"promptTokenCount":12}))

    usage.prompt_token_count.should eq(12)
    usage.total_token_count.should eq(0)
  end

  it "preserves cached and reasoning token accounting in normalized responses" do
    response = Crig::Providers::Gemini::GenerateContentResponse.from_json(%({
      "responseId":"resp_1","candidates":[{
        "content":{"role":"model","parts":[{"text":"answer"}]},"finishReason":"STOP"
      }],"usageMetadata":{
        "promptTokenCount":40,"cachedContentTokenCount":20,"candidatesTokenCount":30,
        "totalTokenCount":100,"thoughtsTokenCount":10,"toolUsePromptTokenCount":12
      }
    }))

    usage = response.to_completion_response.usage
    usage.input_tokens.should eq(40)
    usage.cached_input_tokens.should eq(20)
    usage.output_tokens.should eq(30)
    usage.reasoning_tokens.should eq(10)
    usage.tool_use_prompt_tokens.should eq(12)
    usage.total_tokens.should eq(100)
  end
end

describe Crig::Providers::Gemini::ModalityTokenCount do
  it "deserializes a modality without its zero proto3 token count" do
    count = Crig::Providers::Gemini::ModalityTokenCount.from_json(%({"modality":"TEXT"}))

    count.token_count.should eq(0)
  end
end
