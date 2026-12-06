require "../../../spec_helper"

# The pinned `providers/gemini/completion.rs::usage_of` reads the reply's
# `usageMetadata`: input folds in the hosted-tool prompt, output folds in the
# thoughts, and the total is their sum (upstream #2631). The total Gemini
# reports is not trusted.
private def gemini_usage_of(usage : String) : Crig::Completion::Usage
  Crig::Providers::Gemini::Wire::GenerateContentFields.usage_of(%({"usageMetadata":#{usage}})) ||
    raise "the reply reports usage"
end

describe "Gemini usage normalization" do
  it "derives the total from the components it read" do
    usage = gemini_usage_of(%({"promptTokenCount":12}))

    usage.input_tokens.should eq(12)
    usage.output_tokens.should eq(0)
    # The provider sent no total, and the normalized one is the components' sum.
    usage.total_tokens.should eq(12)
  end

  it "folds cache and reasoning accounting into the normalized response usage" do
    response = gemini_unary(%({
      "responseId":"resp_1","candidates":[{
        "content":{"role":"model","parts":[{"text":"answer"}]},"finishReason":"STOP"
      }],"usageMetadata":{
        "promptTokenCount":40,"cachedContentTokenCount":20,"candidatesTokenCount":30,
        "totalTokenCount":92,"thoughtsTokenCount":10,"toolUsePromptTokenCount":12
      }
    }))

    usage = response.usage
    usage.input_tokens.should eq(52)
    usage.cached_input_tokens.should eq(20)
    usage.output_tokens.should eq(40)
    usage.reasoning_tokens.should eq(10)
    usage.tool_use_prompt_tokens.should eq(12)
    # The components' sum wins over the reported total.
    usage.total_tokens.should eq(92)
  end

  it "folds tool-use into input and thoughts into output" do
    usage = gemini_usage_of(%({
      "promptTokenCount":40,"cachedContentTokenCount":20,"candidatesTokenCount":30,
      "totalTokenCount":92,"thoughtsTokenCount":10,"toolUsePromptTokenCount":12
    }))

    usage.input_tokens.should eq(52)
    usage.cached_input_tokens.should eq(20)
    usage.output_tokens.should eq(40)
    usage.reasoning_tokens.should eq(10)
    usage.tool_use_prompt_tokens.should eq(12)
    usage.total_tokens.should eq(92)
  end

  it "omits absent counters from the sum" do
    usage = gemini_usage_of(%({
      "promptTokenCount":20,"candidatesTokenCount":30,"totalTokenCount":50
    }))

    usage.input_tokens.should eq(20)
    # A counter Gemini did not send is unknown, not zero (`Option` upstream).
    usage.cached_input_tokens.should be_nil
    usage.output_tokens.should eq(30)
    usage.reasoning_tokens.should be_nil
    usage.tool_use_prompt_tokens.should be_nil
    usage.total_tokens.should eq(50)
  end

  # upstream `test_streaming_completion_response_token_usage`: the counters the
  # metadata carried are reported, and the total is input plus output — the
  # wire's own `totalTokenCount` is not trusted.
  it "reports only the counters the metadata carried" do
    usage = gemini_usage_of(%({
      "promptTokenCount":75,"candidatesTokenCount":75,"totalTokenCount":150
    }))

    usage.input_tokens.should eq(75)
    usage.output_tokens.should eq(75)
    usage.reasoning_tokens.should be_nil
    usage.cached_input_tokens.should be_nil
    usage.total_tokens.should eq(150)
  end

  # A streamed reply's document is the `generateContent` body a unary reply's
  # bytes are: the usage rides at the top level and the finish reason inside its
  # candidate, as the unary body states them.
  it "reports the usage a streamed reply accumulated, from its rebuilt body" do
    response = gemini_stream([
      %({"candidates":[{"content":{"parts":[{"text":"hi"}],"role":"model"},"index":0}],"usageMetadata":{"promptTokenCount":5}}),
      %({"candidates":[{"content":{"parts":[],"role":"model"},"finishReason":"STOP","index":0}],"usageMetadata":{"promptTokenCount":5,"candidatesTokenCount":2,"totalTokenCount":7}}),
    ])

    # The latest report wins, and it is the one the streamed body states.
    response.usage.input_tokens.should eq(5)
    response.usage.output_tokens.should eq(2)
    response.usage.total_tokens.should eq(7)
    response.raw_response["usageMetadata"]["promptTokenCount"].as_i.should eq(5)
    response.raw_response["candidates"][0]["finishReason"].as_s.should eq("STOP")
    response.raw_response["candidates"][0]["content"]["parts"].as_a.first["text"].as_s
      .should eq("hi")
  end
end

describe Crig::Providers::Gemini::ModalityTokenCount do
  it "deserializes a modality without its zero proto3 token count" do
    count = Crig::Providers::Gemini::ModalityTokenCount.from_json(%({"modality":"TEXT"}))

    count.token_count.should eq(0)
  end
end
