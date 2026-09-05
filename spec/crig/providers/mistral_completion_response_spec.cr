require "../../spec_helper"

describe Crig::Providers::Mistral::CompletionResponse do
  it "preserves response metadata and normalizes the finish reason" do
    response = Crig::Providers::Mistral::CompletionResponse.from_json_value(JSON.parse(%({
      "id":"cmpl_123","object":"chat.completion","model":"mistral-small-latest","created":1,
      "choices":[{"index":0,"message":{"role":"assistant","content":"done"},"finish_reason":"length"}]
    }))).to_completion_response

    response.response_id.should eq("cmpl_123")
    response.model.should eq("mistral-small-latest")
    response.finish_reason.not_nil!.kind.should eq(Crig::Completion::FinishReason::Kind::Length)
  end

  it "deserializes array and null assistant content" do
    response = Crig::Providers::Mistral::CompletionResponse.from_json(%({
      "id":"cmpl-1","object":"chat.completion","created":1,"model":"mistral-small-latest",
      "choices":[
        {"index":0,"message":{"role":"assistant","content":[{"type":"text","text":"Hello"},{"type":"text","text":" world"}]},"finish_reason":"stop"},
        {"index":1,"message":{"role":"assistant","content":null,"tool_calls":[{"id":"call_1","type":"function","function":{"name":"add","arguments":"{\\"x\\":1}"}}]},"finish_reason":"tool_calls"}
      ],"usage":{"prompt_tokens":1,"completion_tokens":2,"total_tokens":3}
    }))

    response.choices[0].message.content.should eq("Hello world")
    response.choices[1].message.content.should eq("")
    response.choices[1].message.tool_calls[0].function.name.should eq("add")
  end

  it "keeps a length-truncated tool call from destroying the response" do
    response = Crig::Providers::Mistral::CompletionResponse.from_json(%({
      "id":"cmpl-1","object":"chat.completion","created":1,"model":"mistral-small-latest",
      "choices":[{
        "index":0,
        "message":{"role":"assistant","content":"Recording that now.","tool_calls":[{
          "id":"call_1","type":"function",
          "function":{"name":"record","arguments":"{\\"note\\": \\"How to bake sour"}
        }]},
        "finish_reason":"length"
      }],
      "usage":{"prompt_tokens":30,"completion_tokens":32,"total_tokens":62}
    }))

    normalized = response.to_completion_response
    normalized.choice.size.should eq(1)
    normalized.choice.to_a[0].text.not_nil!.text.should eq("Recording that now.")
    normalized.usage.total_tokens.should eq(62)
  end

  it "rejects malformed arguments on a completed tool call" do
    expect_raises(Crig::Completion::CompletionError) do
      Crig::Providers::Mistral::CompletionResponse.from_json(%({
        "id":"cmpl-1","object":"chat.completion","created":1,"model":"mistral-small-latest",
        "choices":[{"index":0,"message":{"role":"assistant","content":null,"tool_calls":[{
          "id":"call_1","type":"function",
          "function":{"name":"record","arguments":"{\\"note\\":"}
        }]},"finish_reason":"tool_calls"}],
        "usage":{"prompt_tokens":1,"completion_tokens":2,"total_tokens":3}
      }))
    end
  end
end
