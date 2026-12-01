require "../../../../spec_helper"

private alias ADC = Crig::Completion
private alias ADW = Crig::Providers::Anthropic::Wire

private def ad_capture(wire, mode, tools = true, params = JSON.parse(%({"tools":[{"type":"web_search_20250305","name":"web_search"}]})))
  item = JSON.parse(%({"type":"text","text":"answer","extra":"native"}))
  origin = ADC::Origin.new("anthropic.messages", wire.provider.dialect.name, wire.model)
  turn = ADC::AssistantMessage.new([ADC::AssistantContent.text("answer").with_native(item)], origin, ADC::StopReason.stop)
  request = ADC::Request::CompletionRequest.new(
    chat_history: [ADC::Message.user("q"), ADC::Message.assistant(turn), ADC::Message.user("next")], max_tokens: 32,
    tools: tools ? [ADC::ToolDefinition.new("lookup", "lookup", JSON.parse(%({"type":"object","properties":{}})))] : [] of ADC::ToolDefinition,
    additional_params: params,
  )
  reply = %({"type":"message","id":"reply","model":"m","role":"assistant","content":[{"type":"text","text":"ok"}],"stop_reason":"end_turn","usage":{"input_tokens":1,"output_tokens":1}})
  frames = if mode.streaming?
             [
               %({"type":"message_start","message":{"id":"reply","model":"m","role":"assistant","content":[],"usage":{"input_tokens":1,"output_tokens":0}}}),
               %({"type":"content_block_start","index":0,"content_block":{"type":"text","text":"ok"}}),
               %({"type":"content_block_stop","index":0}),
               %({"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":{"output_tokens":1}}),
               %({"type":"message_stop"}),
             ].map { |frame| Crig::HttpClient::WireFrame.text(frame) }
           else
             [Crig::HttpClient::WireFrame.text(reply)]
           end
  transport = WireSpecStreamTransport.new(frames)
  driver = Crig::Driver::Model.new(wire, transport)
  if mode.streaming?
    driver.stream(request).finish
  else
    driver.call(request)
  end
  payload = transport.payloads[0]
  {JSON.parse(String.new(payload.body.bytes || raise "body")), payload.request.headers}
end

describe "configured Messages native driver requests" do
  it "uses native history and eager tool input on every dialect in both modes" do
    ADW::Dialects.all.each do |dialect|
      wire = Crig::Providers::Anthropic::AnthropicConfig.with_key(dialect, "k").completion("some-model")
      Crig::Wire::Mode.values.each do |mode|
        body, headers = ad_capture(wire, mode)
        body["messages"][1]["content"][0].should eq(JSON.parse(%({"type":"text","text":"answer","extra":"native"})))
        body["tools"].as_a.map { |tool| tool["eager_input_streaming"]? }.should eq([JSON::Any.new(true), nil])
        headers["x-api-key"].should eq("k")
        headers.has_key?("anthropic-beta").should be_false
        body["stream"]?.should eq(mode.streaming? ? JSON::Any.new(true) : nil)
        no_tools, _ = ad_capture(wire, mode, tools: false)
        no_tools["tools"].as_a.map { |tool| tool["eager_input_streaming"]? }.should eq([nil])
      end
    end
  end

  it "falls back to the beta flag or off without changing provider tools" do
    provider = Crig::Providers::Anthropic::AnthropicConfig.new("k").with_beta("files-api-2025-04-14")
    Crig::Wire::Mode.values.each do |mode|
      beta = provider.completion("claude-sonnet-4-6").with_tool_input_streaming(ADW::ToolInputStreaming::BetaHeader)
      body, headers = ad_capture(beta, mode)
      body["tools"].as_a.map { |tool| tool["eager_input_streaming"]? }.should eq([nil, nil])
      headers["anthropic-beta"].should eq("files-api-2025-04-14,fine-grained-tool-streaming-2025-05-14")
      _, empty_headers = ad_capture(beta, mode, tools: false)
      empty_headers["anthropic-beta"].should eq("files-api-2025-04-14")
      off = provider.completion("claude-sonnet-4-6").with_tool_input_streaming(ADW::ToolInputStreaming::Off)
      off_body, off_headers = ad_capture(off, mode)
      off_body["tools"].as_a.map { |tool| tool["eager_input_streaming"]? }.should eq([nil, nil])
      off_headers["anthropic-beta"].should eq("files-api-2025-04-14")
    end
  end

  it "reads streaming settings, defaults old stored wires to eager and deduplicates extra flags" do
    provider = Crig::Providers::Anthropic::AnthropicConfig.new("k")
    {"eager" => ADW::ToolInputStreaming::Eager, "beta_header" => ADW::ToolInputStreaming::BetaHeader, "off" => ADW::ToolInputStreaming::Off}.each do |name, value|
      ADW::ToolInputStreaming.from_json(name.to_json).should eq(value)
      JSON.parse(value.to_json).as_s.should eq(name)
    end
    expect_raises(JSON::ParseException) { ADW::ToolInputStreaming.from_json("1") }
    ADW::ToolInputStreaming.values.each do |setting|
      wire = provider.completion("claude-sonnet-4-6").with_tool_input_streaming(setting)
      stored = JSON.parse(wire.to_json)
      restored = ADW::Messages.from_json(stored.to_json)
      restored.tool_input_streaming.should eq(setting)
      stored.as_h.delete("tool_input_streaming")
      ADW::Messages.from_json(stored.to_json).tool_input_streaming.should eq(ADW::ToolInputStreaming::Eager)
    end
    expect_raises(ArgumentError) { ADW::ToolInputStreaming.from_wire("fine_grained") }
    wire = provider.with_beta("fine-grained-tool-streaming-2025-05-14").completion("claude-sonnet-4-6").with_tool_input_streaming(ADW::ToolInputStreaming::BetaHeader)
    _, headers = ad_capture(wire, Crig::Wire::Mode::Streaming)
    headers["anthropic-beta"].should eq("fine-grained-tool-streaming-2025-05-14")
    duplicates = provider.with_beta("a").with_beta("a").completion("claude-sonnet-4-6")
    _, duplicated = ad_capture(duplicates, Crig::Wire::Mode::Unary)
    duplicated["anthropic-beta"].should eq("a,a")
  end

  it "merges raw fields last and joins binding settings without overwriting them" do
    wire = Crig::Providers::Anthropic::AnthropicConfig.new("k").completion("claude-opus-5-5")
    params = JSON.parse(%({"model":"raw","max_tokens":7,"messages":[{"role":"user","content":"raw"}],"thinking":{"type":"adaptive","display":"summarized","block_binding":{"prefix_mismatch_behavior":"error"}}}))
    body, headers = ad_capture(wire, Crig::Wire::Mode::Streaming, params: params)
    body["model"].as_s.should eq("raw")
    body["max_tokens"].as_i.should eq(7)
    body["messages"].should eq(params["messages"])
    body["thinking"].should eq(params["thinking"])
    body["stream"].as_bool.should be_true
    headers["anthropic-beta"].should eq("thinking-binding-controls-2026-08-01")
  end
end
