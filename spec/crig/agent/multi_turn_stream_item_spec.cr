require "../../spec_helper"

# Upstream `MultiTurnStreamItem` (#2723): one item of a streamed run reads back
# from its serialized form on its own, tagged by its member name. The
# `StreamAssistantItem` payload is the core `Item(StreamEvent)` a reply yields,
# so each payload sits under its member key.
private alias MTI = Crig::MultiTurnStreamItem

private def mti_round_trip(item : MTI) : MTI
  MTI.from_json(item.to_json)
end

private def mti_text_item(text : String) : MTI
  MTI.stream_item(SpecNative.item(SpecNative::Event.text(SpecNative.part(0), text)))
end

describe Crig::MultiTurnStreamItem do
  it "tags each member with the pinned camelCase name" do
    call = Crig::Completion::ToolCall.from_wire(
      "call_1", Crig::Completion::ToolFunction.new("lookup", JSON.parse(%({"q":1}))))
    result = Crig::Completion::ToolResult.new(
      Crig::Completion::CallId.from_wire("call_1"), "lookup",
      [Crig::Completion::ToolResultContent.text("found")])
    completion_call = Crig::CompletionCall.new(
      0, Crig::Completion::Usage.new(total_tokens: 3), raw: JSON.parse("{}"))

    {
      mti_text_item("hi")                                     => "streamAssistantItem",
      MTI.tool_call(call)                                     => "toolCall",
      MTI.tool_execution_committed(call)                      => "toolExecutionCommitted",
      MTI.tool_result(result)                                 => "toolResult",
      MTI.completion_call(completion_call)                    => "completionCall",
      MTI.model_turn_retried(2_i64)                           => "modelTurnRetried",
      MTI.final_response("done", Crig::Completion::Usage.new) => "finalResponse",
    }.each do |item, tag|
      JSON.parse(item.to_json)["type"].as_s.should eq(tag)
    end
  end

  it "round-trips each provider stream item a run emits" do
    call = Crig::Completion::ToolCall.from_wire(
      "call_2", Crig::Completion::ToolFunction.new("lookup", JSON.parse(%({"q":2}))))
    items = [
      mti_text_item("hello"),
      MTI.stream_item(SpecNative.item(SpecNative::Event.reasoning(SpecNative.part(1), "thinking"))),
      MTI.stream_item(SpecNative.item(SpecNative::Event.arguments(SpecNative.part(2), %({"q":1})))),
      MTI.stream_item(SpecNative.unknown(JSON.parse(%({"type":"web_search_call"})))),
      MTI.stream_item(SpecNative.item(SpecNative::Event.ended(SpecNative.part(3),
        Crig::Completion::AssistantContent.new(
          Crig::Completion::AssistantContent::Kind::ToolCall, tool_call: call)))),
      MTI.stream_item(SpecNative.item(SpecNative::Event.ended(SpecNative.part(4),
        Crig::Completion::AssistantContent.reasoning("weigh")))),
    ]

    items.each do |item|
      back = mti_round_trip(item)
      back.kind.should eq(item.kind)
      back.assistant_item.not_nil!.kind.should eq(item.assistant_item.not_nil!.kind)
    end

    back = mti_round_trip(items[0]).assistant_item.not_nil!
    back.event.not_nil!.text.should eq("hello")
    back = mti_round_trip(items[1]).assistant_item.not_nil!
    back.event.not_nil!.event.reasoning?.should be_true
    back.event.not_nil!.text.should eq("thinking")
    back = mti_round_trip(items[2]).assistant_item.not_nil!
    back.event.not_nil!.json.should eq(%({"q":1}))
    back = mti_round_trip(items[3]).assistant_item.not_nil!
    back.unknown.not_nil!.value.should eq(JSON.parse(%({"type":"web_search_call"})))
    back = mti_round_trip(items[4]).assistant_item.not_nil!
    back.event.not_nil!.content.not_nil!.tool_call.not_nil!.function.arguments.should eq(JSON.parse(%({"q":2})))
    back = mti_round_trip(items[5]).assistant_item.not_nil!
    back.event.not_nil!.content.not_nil!.reasoning.not_nil!.text.should eq("weigh")
  end

  it "round-trips a model call and its execution commit" do
    call = Crig::Completion::ToolCall.from_wire(
      "call_1", Crig::Completion::ToolFunction.new("lookup", JSON.parse(%({"q":1}))))

    [MTI.tool_call(call), MTI.tool_execution_committed(call)].each do |item|
      back = mti_round_trip(item)
      back.kind.should eq(item.kind)
      back.tool_call.try(&.id.wire).should eq("call_1")
      back.tool_call.try(&.function.name).should eq("lookup")
      back.tool_call.try(&.function.arguments).should eq(JSON.parse(%({"q":1})))
    end
  end

  it "round-trips a tool result" do
    result = Crig::Completion::ToolResult.new(
      Crig::Completion::CallId.from_wire("call_1"), "lookup",
      [Crig::Completion::ToolResultContent.text("found")], error: true)

    back = mti_round_trip(MTI.tool_result(result))
    back.kind.tool_result?.should be_true
    back.tool_result.try(&.call.wire).should eq("call_1")
    back.tool_result.try(&.name).should eq("lookup")
    back.tool_result.try(&.content.first.text.try(&.text)).should eq("found")
    back.tool_result.try(&.error?).should be_true
  end

  it "round-trips a completion call with its identity" do
    call = Crig::CompletionCall.new(
      1, Crig::Completion::Usage.new(input_tokens: 4, total_tokens: 9),
      response_id: "resp_1", provider_request_id: "req_1",
      finish_reason: Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Stop),
      raw: JSON.parse(%({"id":"resp_1"})))

    back = mti_round_trip(MTI.completion_call(call))
    back.kind.completion_call?.should be_true
    parsed = back.completion_call.not_nil!
    parsed.call_index.should eq(1)
    parsed.usage.try(&.total_tokens).should eq(9)
    parsed.response_id.should eq("resp_1")
    parsed.provider_request_id.should eq("req_1")
    parsed.finish_reason.try(&.kind.stop?).should be_true
    parsed.raw.should eq(JSON.parse(%({"id":"resp_1"})))
  end

  it "round-trips a retried turn" do
    back = mti_round_trip(MTI.model_turn_retried(3_i64))
    back.kind.model_turn_retried?.should be_true
    back.turn.should eq(3)
  end

  it "round-trips the final response, deriving its output from the content" do
    response = Crig::PromptResponse.new(
      "ignored",
      Crig::Completion::Usage.new(total_tokens: 5),
      [Crig::Completion::Message.user("hi")],
      [Crig::CompletionCall.new(
        0, Crig::Completion::Usage.new(total_tokens: 5), raw: JSON.parse("{}"))],
      content: Crig::OneOrMany(Crig::Completion::AssistantContent).many([
        Crig::Completion::AssistantContent.reasoning("why"),
        Crig::Completion::AssistantContent.text("the "),
        Crig::Completion::AssistantContent.text("answer"),
      ]))

    back = mti_round_trip(MTI.final_response(response))
    back.kind.final_response?.should be_true
    parsed = back.final_response.not_nil!
    # The wire carries the content, and the output is its text parts, as the
    # pin derives it.
    parsed.output.should eq("the answer")
    parsed.usage.total_tokens.should eq(5)
    parsed.messages.try(&.size).should eq(1)
    parsed.completion_calls.size.should eq(1)
    parsed.content.to_a.map(&.kind.to_s).should eq(["Reasoning", "Text", "Text"])
  end

  it "refuses a payload the member needs" do
    expect_raises(Exception) do
      MTI.from_json(%({"type":"toolCall"}))
    end
    expect_raises(Exception) do
      MTI.from_json(%({"type":"unknownMember"}))
    end
    expect_raises(Exception) do
      MTI.from_json(%({}))
    end
  end
end
