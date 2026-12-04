require "../../../../spec_helper"
require "../../../../support/messages_native_history"
private alias MDC = MessagesNativeHistory

describe "Messages native tool input lifecycle" do
  it "assembles streamed arguments and keeps the caller on the native item" do
    item = JSON.parse(%({"type":"tool_use","id":"toolu_1","name":"lookup","input":{},"caller":{"type":"direct"}}))
    deltas = [JSON.parse({"type" => "input_json_delta", "partial_json" => %({"location":)}.to_json), JSON.parse({"type" => "input_json_delta", "partial_json" => %("Paris"})}.to_json)]
    response = MDC.decode(MDC.reply([MDC.block(0, item, deltas)], "tool_use"))
    response.choice.size.should eq(1)
    call = response.choice[0].tool_call || raise "call"
    call.id.wire.should eq("toolu_1")
    call.function.arguments_value.should eq(JSON.parse(%({"location":"Paris"})))
    expected = item.as_h.dup
    expected["input"] = JSON.parse(%({"location":"Paris"}))
    response.choice[0].native_item.should eq(JSON::Any.new(expected))
    response.message.try(&.stop).should eq(MDC::C::StopReason.tool_use)
  end

  it "keeps object input on retained tool-use items and rebuilds nonobjects" do
    wire = MDC.wire(MDC::A::Wire::Dialects::ZAI, "glm-4.6")
    [JSON.parse(%({"type":"tool_use","id":"call_1","name":"add"})), JSON.parse(%({"type":"tool_use","id":"call_1","name":"add","input":null})), JSON.parse(%({"type":"tool_use","id":"call_1","name":"add","input":"{\\"x\\":1}"}))].each_with_index do |item, index|
      response = MDC.decode([MDC.whole([item], "tool_use")], false, wire)
      native = response.choice[0].native_item
      if index == 2
        native.should be_nil
      else
        native.should eq(JSON.parse(%({"type":"tool_use","id":"call_1","name":"add","input":{}})))
      end
      MDC.sent(response, wire)["messages"][1]["content"][0]["input"].as_h.should_not be_nil
    end
  end

  it "completes open signed blocks and whole calls at the stop reason, leaving cut calls unfinished" do
    ["tool_use", "max_tokens"].each do |reason|
      ["{\"x\":1}", "{\"x\":"].each do |input|
        blocks = [MDC.block(0, JSON.parse(%({"type":"thinking","thinking":"plan","signature":"sig"}))), MDC.block(1, JSON.parse(%({"type":"tool_use","id":"toolu_a","name":"f","input":{}})), [JSON.parse({"type" => "input_json_delta", "partial_json" => input}.to_json)])].map { |block| block.reject { |frame| frame["type"].as_s == "content_block_stop" } }
        response = MDC.decode(MDC.reply(blocks, reason))
        response.choice[0].native_item.should eq(JSON.parse(%({"type":"thinking","thinking":"plan","signature":"sig"})))
        if input.ends_with?('}')
          response.choice[1].native_item.try(&.["input"]).should eq(JSON.parse(%({"x":1})))
          response.message.try(&.stop).should eq(reason == "tool_use" ? MDC::C::StopReason.tool_use : MDC::C::StopReason.length)
        else
          response.choice[1].native_item.should be_nil
          if reason == "tool_use"
            response.message.try(&.stop.try(&.failure?)).should be_true
          else
            response.message.try(&.stop).should eq(MDC::C::StopReason.length)
          end
        end
      end
    end
  end

  it "refuses input streamed to text, malformed deltas and missing indices" do
    [JSON.parse(%({"type":"input_json_delta","partial_json":"{}"})), JSON.parse(%({"text":"hello"})), JSON.parse(%({"type":"text_delta","text":42}))].each do |delta|
      expect_raises(Crig::ProviderError) { MDC.decode(MDC.reply([MDC.block(0, JSON.parse(%({"type":"text","text":""})), [delta])])) }
    end
    expect_raises(Crig::ProviderError, /index/) { MDC.decode([JSON.parse(%({"type":"content_block_stop"}))]) }
  end

  it "opens a missing text/thinking start from the first delta" do
    [{"text_delta", "text", "hi"}, {"thinking_delta", "thinking", "plan"}].each do |kind, key, value|
      frames = [JSON.parse({"type" => "content_block_delta", "index" => 0, "delta" => {"type" => kind, key => value}}.to_json), JSON.parse(%({"type":"content_block_stop","index":0}))]
      response = MDC.decode(MDC.reply([frames]))
      (response.choice[0].text.try(&.text) || response.choice[0].reasoning.try(&.text)).should eq(value)
    end
  end
end
