require "../../../spec_helper"

private def openrouter_reasoning_response(details : String) : Crig::Providers::OpenRouter::CompletionResponse
  Crig::Providers::OpenRouter::CompletionResponse.from_json(%({
    "id":"resp_reasoning","object":"chat.completion","created":1,"model":"openrouter/test-model",
    "choices":[{"index":0,"finish_reason":"stop","message":{
      "role":"assistant","content":"hello","reasoning":null,"reasoning_details":#{details}
    }}]
  }))
end

private def openrouter_reasoning_blocks(response : Crig::Providers::OpenRouter::CompletionResponse) : Array(Crig::Completion::Reasoning)
  response.to_completion_response.choice.to_a.compact_map(&.reasoning)
end

describe "OpenRouter indexed reasoning details" do
  it "orders details by their vendor index" do
    blocks = openrouter_reasoning_blocks(openrouter_reasoning_response(%([
      {"type":"reasoning.summary","id":"rs_order","index":1,"summary":"second"},
      {"type":"reasoning.summary","id":"rs_order","index":0,"summary":"first"}
    ])))

    blocks.size.should eq(1)
    blocks.first.id.should eq("rs_order")
    blocks.first.content.map(&.summary).should eq(["first", "second"])
  end

  it "keeps details with distinct IDs in separate blocks" do
    blocks = openrouter_reasoning_blocks(openrouter_reasoning_response(%([
      {"type":"reasoning.summary","id":"rs_a","summary":"a1"},
      {"type":"reasoning.summary","id":"rs_b","summary":"b1"},
      {"type":"reasoning.summary","id":"rs_a","summary":"a2"}
    ])))

    blocks.map(&.id).should eq(["rs_a", "rs_b"])
    blocks[0].content.map(&.summary).should eq(["a1", "a2"])
    blocks[1].content.map(&.summary).should eq(["b1"])
  end
end
