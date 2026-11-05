require "../../spec_helper"

describe "v0.42 canonical streaming model" do
  it "keeps accumulation keys distinct from durable provider handles" do
    Crig::WireId.new("").should be_nil
    Crig::WireId.new("call_1").not_nil!.to_s.should eq("call_1")

    ids = Crig::SyntheticIds.new(Crig::MintKind::Reasoning)
    first = ids.mint
    second = ids.mint

    first.should_not eq(second)
    first.should_not eq(Crig::StreamPartId.wire("rs_1"))
    first.minted?.should be_true
  end

  it "normalizes terminal identity without fabricating empty provider IDs" do
    terminal = Crig::StreamFinal.new(
      provider: "openai",
      raw: JSON.parse(%({"id":"chatcmpl_1","tier":"priority"})),
      usage: Crig::Completion::Usage.new(total_tokens: 3),
      message_id: "",
      response_id: "chatcmpl_1",
      provider_request_id: "",
      model: "gpt-test",
      finish_reason: Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Stop),
    )

    terminal.message_id.should be_nil
    terminal.response_id.should eq("chatcmpl_1")
    terminal.provider_request_id.should be_nil
    terminal.raw["tier"].as_s.should eq("priority")
  end

  it "accumulates text, reasoning, and tools in arrival order with stable tool correlation" do
    parts = Crig::PartsAccumulator.new
    reasoning_id = Crig::StreamPartId.wire("rs_1")
    tool_id = Crig::StreamPartId.wire("call_1")

    parts.text_delta("before ")
    parts.reasoning_delta(reasoning_id, Crig::WireId.new("rs_1"), "think")
    internal_id = parts.tool_name_delta(tool_id, "weather")
    parts.tool_arguments_delta(tool_id, %({"city":"Denver"}))
    completed = parts.tool_input_end(Crig::ToolInputEnd.new(tool_id, Crig::UnparseableToolInput::Drop))
    parts.text_delta("after")

    completed.not_nil!.internal_call_id.should eq(internal_id)
    assembled = parts.finish
    assembled.map(&.kind).should eq([
      Crig::Completion::AssistantContent::Kind::Text,
      Crig::Completion::AssistantContent::Kind::Reasoning,
      Crig::Completion::AssistantContent::Kind::ToolCall,
      Crig::Completion::AssistantContent::Kind::Text,
    ])
    assembled[2].tool_call.not_nil!.function.arguments["city"].as_s.should eq("Denver")
  end

  it "treats a repeated tool end as an idempotent no-op" do
    parts = Crig::PartsAccumulator.new
    id = Crig::StreamPartId.wire("call_1")
    parts.tool_name_delta(id, "weather")
    parts.tool_arguments_delta(id, "{}")

    parts.tool_input_end(Crig::ToolInputEnd.new(id, Crig::UnparseableToolInput::Drop)).should_not be_nil
    parts.tool_input_end(Crig::ToolInputEnd.new(id, Crig::UnparseableToolInput::Drop)).should be_nil

    parts.finish.count(&.kind.tool_call?).should eq(1)
  end

  it "drives the shared stream through explicit start, delta, and end events" do
    text_id = Crig::StreamPartId.wire("content_0")
    reasoning_id = Crig::StreamPartId.wire("reasoning_0")
    tool_id = Crig::StreamPartId.wire("call_1")
    terminal = Crig::MockResponse.new(4)

    stream = Crig::StreamingCompletionResponse(Crig::MockResponse).stream_raw_choices([
      Crig::RawStreamingChoice(Crig::MockResponse).text_start(text_id),
      Crig::RawStreamingChoice(Crig::MockResponse).message("visible"),
      Crig::RawStreamingChoice(Crig::MockResponse).text_end(text_id),
      Crig::RawStreamingChoice(Crig::MockResponse).reasoning_start(reasoning_id, Crig::WireId.new("rs_1")),
      Crig::RawStreamingChoice(Crig::MockResponse).reasoning_delta("reasoning_0", "thought"),
      Crig::RawStreamingChoice(Crig::MockResponse).reasoning_end(reasoning_id),
      Crig::RawStreamingChoice(Crig::MockResponse).tool_call_delta(tool_id, Crig::ToolCallDeltaContent.name("weather")),
      Crig::RawStreamingChoice(Crig::MockResponse).tool_input_end(Crig::ToolInputEnd.new(tool_id, Crig::UnparseableToolInput::Drop)),
      Crig::RawStreamingChoice(Crig::MockResponse).final_response(terminal),
    ])

    items = stream.consume
    completed_tool = items.select(&.kind.tool_call?).last
    completed_tool.not_nil!.internal_call_id.not_nil!.should_not be_empty

    assembled = stream.to_completion_response.choice.to_a
    assembled.map(&.kind).should eq([
      Crig::Completion::AssistantContent::Kind::Text,
      Crig::Completion::AssistantContent::Kind::Reasoning,
      Crig::Completion::AssistantContent::Kind::ToolCall,
    ])
    assembled[1].reasoning.not_nil!.id.should eq("rs_1")
  end

  it "applies the adapter's malformed-tool-input policy without losing correlation" do
    id = Crig::StreamPartId.wire("call_1")
    parts = Crig::PartsAccumulator.new
    correlation = parts.tool_name_delta(id, "weather")
    parts.tool_arguments_delta(id, "{")

    completed = parts.tool_input_end(Crig::ToolInputEnd.new(id, Crig::UnparseableToolInput::EmptyObject))

    completed.not_nil!.internal_call_id.should eq(correlation)
    completed.not_nil!.tool_call.function.arguments.as_h.should be_empty
  end

  it "fails an unparseable tool input as the unified malformed-input failure" do
    id = Crig::StreamPartId.wire("call_1")
    parts = Crig::PartsAccumulator.new
    parts.tool_name_delta(id, "weather")
    parts.tool_arguments_delta(id, "{not json")

    error = expect_raises(Crig::ProviderError) do
      parts.tool_input_end(
        Crig::ToolInputEnd.new(id, Crig::UnparseableToolInput::Error, call_id: "call_abc"),
      )
    end

    input = error.malformed_input.not_nil!
    input.tool_name.should eq("weather")
    input.call_id.should eq("call_abc")
    input.raw.should eq("{not json")
    error.kind.response?.should be_true
    error.message.not_nil!.should contain("tool call `weather` arrived with malformed JSON input")
  end

  it "does not resurrect a finished reasoning entity, but reopens it after a new delta" do
    id = Crig::StreamPartId.wire("reasoning_0")
    parts = Crig::PartsAccumulator.new
    parts.reasoning_delta(id, nil, "first")
    parts.reasoning_end(id).should_not be_nil
    parts.reasoning_end(id).should be_nil
    parts.reasoning_delta(id, nil, "second")
    parts.reasoning_end(id).should_not be_nil

    parts.finish.compact_map(&.reasoning).map(&.display_text).should eq(["first", "second"])
  end

  it "surfaces unknown provider frames without adding them to assistant history" do
    stream = Crig::StreamingCompletionResponse(Crig::MockResponse).stream_raw_choices([
      Crig::RawStreamingChoice(Crig::MockResponse).unknown(JSON.parse(%({"vendor_event":"future"}))),
      Crig::RawStreamingChoice(Crig::MockResponse).final_response(Crig::MockResponse.new(1)),
    ])

    item = stream.next_item.not_nil!
    item.kind.unknown?.should be_true
    item.unknown.not_nil!["vendor_event"].as_s.should eq("future")
    stream.consume
    stream.to_completion_response.choice.to_a.size.should eq(1)
  end

  it "propagates a canonical terminal record into the normalized completion response" do
    terminal = Crig::StreamFinal.new(
      provider: "openai",
      raw: JSON.parse(%({"id":"chatcmpl_1","service_tier":"priority"})),
      usage: Crig::Completion::Usage.new(total_tokens: 7),
      response_id: "chatcmpl_1",
      provider_request_id: "req_1",
      model: "gpt-test",
      finish_reason: Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Stop),
    )
    stream = Crig::StreamingCompletionResponse(Crig::StreamFinal).stream_raw_choices([
      Crig::RawStreamingChoice(Crig::StreamFinal).message("done"),
      Crig::RawStreamingChoice(Crig::StreamFinal).final_response(terminal),
    ])

    stream.consume
    response = stream.to_completion_response

    response.provider.should eq("openai")
    response.usage.total_tokens.should eq(7)
    response.response_id.should eq("chatcmpl_1")
    response.provider_request_id.should eq("req_1")
    response.metadata.raw["service_tier"].as_s.should eq("priority")
  end

  it "preserves provider-native terminal items while attaching their canonical terminal metadata" do
    terminal = Crig::StreamFinal.new(
      provider: "openai",
      raw: JSON.parse(%({"id":"chatcmpl_2"})),
      usage: Crig::Completion::Usage.new(total_tokens: 2),
      response_id: "chatcmpl_2",
    )
    raw_terminal = Crig::MockResponse.new(2)
    stream = Crig::StreamingCompletionResponse(Crig::MockResponse).stream_raw_choices(
      [Crig::RawStreamingChoice(Crig::MockResponse).final_response(raw_terminal)],
      terminal,
    )

    item = stream.next_item.not_nil!
    item.final.should eq(raw_terminal)
    stream.to_completion_response.response_id.should eq("chatcmpl_2")
  end
end
