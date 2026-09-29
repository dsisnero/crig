require "../../../spec_helper"

private def openrouter_refusal_response(message : String) : Crig::Providers::OpenRouter::CompletionResponse
  Crig::Providers::OpenRouter::CompletionResponse.from_json(%({
    "id":"gen-refusal","object":"chat.completion","created":1,"model":"openai/gpt-4o",
    "choices":[{"index":0,"finish_reason":"stop","message":#{message}}]
  }))
end

private def openrouter_refusal_texts(response : Crig::Providers::OpenRouter::CompletionResponse) : Array(String)
  response.to_completion_response.choice.to_a.compact_map(&.text).map(&.text)
end

describe "OpenRouter refusal normalization" do
  it "surfaces refusals for null, missing, and empty assistant content" do
    null_content = openrouter_refusal_response(%({"role":"assistant","content":null,"refusal":"No."}))
    missing_content = openrouter_refusal_response(%({"role":"assistant","refusal":"No."}))
    empty_content = openrouter_refusal_response(%({"role":"assistant","content":"","refusal":"No."}))

    openrouter_refusal_texts(null_content).should eq(["No."])
    openrouter_refusal_texts(missing_content).should eq(["No."])
    openrouter_refusal_texts(empty_content).should eq(["", "No."])
  end

  it "defers to visible content and a refusal content part" do
    visible = openrouter_refusal_response(%({"role":"assistant","content":"Here is the answer.","refusal":"No."}))
    refusal_part = openrouter_refusal_response(%({"role":"assistant","content":[{"type":"refusal","refusal":"part refusal"}],"refusal":"sibling refusal"}))

    openrouter_refusal_texts(visible).should eq(["Here is the answer."])
    openrouter_refusal_texts(refusal_part).should eq(["part refusal"])
  end

  it "does not synthesize an empty refusal or disturb a tool-only turn" do
    tool_only = openrouter_refusal_response(%({
      "role":"assistant","content":null,"refusal":"",
      "tool_calls":[{"id":"call_1","type":"function","function":{"name":"ping","arguments":"{}"}}]
    }))

    choice = tool_only.to_completion_response.choice.to_a
    openrouter_refusal_texts(tool_only).should eq([] of String)
    choice.size.should eq(1)
    choice.first.tool_call.not_nil!.function.name.should eq("ping")
  end

  it "keeps refusal text beside tool calls and reasoning details" do
    tool_call = openrouter_refusal_response(%({
      "role":"assistant","content":null,"refusal":"I can't help with that.",
      "tool_calls":[{"id":"call_1","type":"function","function":{"name":"ping","arguments":"{}"}}]
    }))
    reasoning = openrouter_refusal_response(%({
      "role":"assistant","content":null,"refusal":"I can't help with that.",
      "reasoning_details":[{"type":"reasoning.summary","id":"rs_1","format":"openai-responses-v1","index":0,"summary":"considered"}]
    }))

    tool_choice = tool_call.to_completion_response.choice.to_a
    openrouter_refusal_texts(tool_call).should eq(["I can't help with that."])
    tool_choice.any?(&.kind.tool_call?).should be_true
    openrouter_refusal_texts(reasoning).should eq(["I can't help with that."])
    reasoning.to_completion_response.choice.to_a.any?(&.kind.reasoning?).should be_true
  end

  it "keeps raw refusal metadata and normalized text in step" do
    response = openrouter_refusal_response(%({"role":"assistant","content":null,"refusal":"blocked"}))

    response.choices.first.message.refusal.should eq("blocked")
    openrouter_refusal_texts(response).should eq(["blocked"])
  end
end
