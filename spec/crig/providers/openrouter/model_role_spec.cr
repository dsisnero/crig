require "../../../spec_helper"

describe "OpenRouter Gemini model responses" do
  it "normalizes the documented model role into assistant content" do
    response = Crig::Providers::OpenRouter::CompletionResponse.from_json(%({
      "id":"gen-gemini","provider":"Google","model":"google/gemini-2.5-pro-exp-03-25:free",
      "object":"chat.completion","created":1743780565,
      "choices":[{"index":0,"finish_reason":"stop","native_finish_reason":"STOP","message":{
        "role":"model","content":"CONTENT","refusal":null,"reasoning":null
      }}],
      "usage":{"prompt_tokens":669,"completion_tokens":5,"total_tokens":674}
    }))

    converted = response.to_completion_response
    converted.choice.compact_map(&.text).map(&.text).should eq(["CONTENT"])
    converted.usage.input_tokens.should eq(669)
    converted.usage.output_tokens.should eq(5)
    converted.finish_reason.not_nil!.kind.stop?.should be_true
  end
end
