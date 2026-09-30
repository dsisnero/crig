require "../../../spec_helper"

private def openrouter_truncation_response(
  message : String,
  finish_reason : String? = "length",
  native_finish_reason : String? = nil,
  usage : String? = nil,
) : Crig::Providers::OpenRouter::CompletionResponse
  Crig::Providers::OpenRouter::CompletionResponse.from_json(%({
    "id":"gen-truncated","object":"chat.completion","created":1,"model":"openai/gpt-4.1-mini",
    "choices":[{"index":0,"finish_reason":#{finish_reason.to_json},"native_finish_reason":#{native_finish_reason.to_json},"message":#{message}}],
    "usage":#{usage || "null"}
  }))
end

describe "OpenRouter truncated tool arguments" do
  it "drops only malformed tool calls when the normalized reason is length" do
    response = openrouter_truncation_response(%({
      "role":"assistant","content":"Acknowledged.",
      "tool_calls":[
        {"id":"call_1","type":"function","function":{"name":"page","arguments":"{\\"team\\":\\"platform\\"}"}},
        {"id":"call_2","type":"function","function":{"name":"file_report","arguments":"{\\"summary\\": "}}
      ]
    }), usage: %({"prompt_tokens":10,"completion_tokens":24,"total_tokens":34}))

    converted = response.to_completion_response
    converted.finish_reason.not_nil!.kind.length?.should be_true
    converted.choice.compact_map(&.text).map(&.text).should eq(["Acknowledged."])
    converted.choice.select(&.kind.tool_call?).map { |item| item.tool_call.not_nil!.function.name }.should eq(["page"])
    converted.usage.total_tokens.should eq(34)
  end

  it "uses native max_output_tokens only when the normalized reason is absent" do
    response = openrouter_truncation_response(
      %({"role":"assistant","content":"still useful","tool_calls":[{"id":"call_1","type":"function","function":{"name":"lookup","arguments":"{\\"q\\":"}}]}),
      finish_reason: nil,
      native_finish_reason: "max_output_tokens",
    )

    converted = response.to_completion_response
    converted.finish_reason.not_nil!.kind.length?.should be_true
    converted.choice.compact_map(&.text).map(&.text).should eq(["still useful"])
    converted.choice.any?(&.kind.tool_call?).should be_false
  end

  it "preserves empty length and content-filter terminal turns" do
    length = openrouter_truncation_response(%({"role":"assistant","content":null,"tool_calls":[{"id":"call_1","type":"function","function":{"name":"lookup","arguments":""}}]}), usage: %({"prompt_tokens":10,"completion_tokens":1,"total_tokens":11}))
    filter = openrouter_truncation_response(%({"role":"assistant","content":null}), finish_reason: "content_filter")

    length_converted = length.to_completion_response
    length_converted.choice.should eq([] of Crig::Completion::AssistantContent)
    length_converted.finish_reason.not_nil!.kind.length?.should be_true
    length_converted.usage.total_tokens.should eq(11)
    filter_converted = filter.to_completion_response
    filter_converted.choice.should eq([] of Crig::Completion::AssistantContent)
    filter_converted.finish_reason.not_nil!.kind.content_filter?.should be_true
  end

  it "keeps malformed completed tool calls loud even beside native length metadata" do
    expect_raises(JSON::ParseException) do
      openrouter_truncation_response(
        %({"role":"assistant","content":"","tool_calls":[{"id":"call_1","type":"function","function":{"name":"lookup","arguments":"{\\"q\\":"}}]}),
        finish_reason: "tool_calls",
        native_finish_reason: "max_output_tokens",
      )
    end
  end
end
