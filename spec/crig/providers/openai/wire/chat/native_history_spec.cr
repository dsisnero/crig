require "../../../../../spec_helper"
private alias CNH = ChatNativeHistory
private alias CND = Crig::Providers::OpenAI::Wire::Dialects
private alias CNC = Crig::Completion

describe "Chat native history (pinned v0.44 history_tests.rs)" do
  it "keeps Mistral thinking parts as reasoning in both modes and replays them" do
    wire = CNH.wire(CND::MISTRAL, "magistral-medium-latest")
    message = JSON.parse({"role" => "assistant", "content" => [CNH.thinking("plan it"), JSON.parse(%q({"type":"text","text":"Hi"}))]}.to_json)
    frames = [CNH.chunk(JSON.parse({"role" => "assistant", "content" => [CNH.thinking("plan ")]}.to_json)), CNH.chunk(JSON.parse({"content" => [CNH.thinking("it")]}.to_json)), CNH.chunk(JSON.parse(%q({"content":"Hi"})), "stop"), "[DONE]"]
    [CNH.decode(wire, [CNH.whole(message)]), CNH.decode(wire, frames, true)].each do |response|
      response.choice.map(&.kind.to_s).should eq(%w[Reasoning Text])
      response.choice[0].reasoning.try(&.text).should eq("plan it")
      response.choice[1].text.try(&.text).should eq("Hi")
      CNH.sent(wire, [CNC::Message.user("q"), CNH.turn(response)])["messages"][1].should eq(message)
    end
  end

  it "keeps a custom call when a sibling text block is edited" do
    wire = CNH.wire(CND::OPENAI, "gpt-5.2")
    message = JSON.parse(%q({"role":"assistant","content":"grepping now","tool_calls":[{"id":"call_c","type":"custom","custom":{"name":"grep","input":"rig"}}]}))
    response = CNH.decode(wire, [CNH.whole(message, "tool_calls")])
    stored = JSON.parse(CNH.turn(response).to_json)
    stored["content"][0].as_h["text"] = JSON::Any.new("edited")
    body = CNH.sent(wire, [CNC::Message.user("q"), CNC::Message.from_json(stored.to_json), CNH.result("call_c", "grep", "found")])
    message.as_h["content"] = JSON::Any.new("edited")
    body["messages"][1].should eq(message)
  end

  it "keeps response-only fields out of replay" do
    wire = CNH.wire(CND::OPENAI, "gpt-4o-audio-preview")
    message = JSON.parse(%q({"role":"assistant","content":"see rig.rs","annotations":[{"type":"url_citation","url_citation":{"url":"https://rig.rs"}}],"audio":{"id":"audio_1","data":"UklG","expires_at":1,"transcript":"see"},"tool_calls":[{"id":"call_1","type":"function","function":{"name":"add","arguments":{"x":1}}}]}))
    response = CNH.decode(wire, [CNH.whole(message, "tool_calls")])
    body = CNH.sent(wire, [CNC::Message.user("q"), CNH.turn(response), CNH.result("call_1", "add", "2")])
    body["messages"][1].should eq(JSON.parse(%q({"role":"assistant","content":"see rig.rs","audio":{"id":"audio_1"},"tool_calls":[{"id":"call_1","type":"function","function":{"name":"add","arguments":"{\"x\":1}"}}]})))
  end

  it "renders a Perplexity tool exchange as text" do
    call = CNC::ToolCall.new("call_1", CNC::ToolFunction.new("lookup", JSON.parse(%q({"q":"rig"}))))
    turn = CNC::AssistantMessage.new([CNC::AssistantContent.new(CNC::AssistantContent::Kind::ToolCall, tool_call: call)], CNC::Origin.new("openai.chat", "openai", "gpt-4.1"), CNC::StopReason.tool_use)
    body = CNH.sent(CNH.wire(CND::PERPLEXITY, "sonar-pro"), [CNC::Message.user("look it up"), CNC::Message.assistant(turn), CNH.result("call_1", "lookup", "crimson")])
    body["messages"].should eq(JSON.parse(%q([{"role":"user","content":"look it up"},{"role":"assistant","content":"[called tool lookup with {\"q\":\"rig\"}]"},{"role":"user","content":"[tool lookup result] crimson\nnext"}])))
  end

  it "attaches native items only when the provider completed them" do
    wire = CNH.wire(CND::DEEPSEEK, "deepseek-v4-flash")
    replies = [{"{\"x\": 1", "length"}, {"{\"x\": 1}", "tool_calls"}].map do |(args, finish)|
      frames = [CNH.chunk(JSON.parse(%q({"role":"assistant","reasoning_content":"plan"}))), CNH.chunk(JSON.parse({"tool_calls" => [{"index" => 0, "id" => "call_1", "type" => "function", "function" => {"name" => "add", "arguments" => args}}]}.to_json), finish), "[DONE]"]
      CNH.decode(wire, frames, true)
    end
    replies[0].choice.map(&.kind.to_s).should eq(%w[Reasoning ToolCall])
    replies[0].choice[0].native_item.should_not be_nil
    replies[0].choice[1].native_item.should be_nil
    replies[1].choice.select(&.kind.tool_call?).all? { |block| !block.native_item.nil? }.should be_true
  end

  it "uses placeholders for every text-only model in the original matrix" do
    image = CNC::Image.base64("iVBORw0KGgo=", CNC::ImageMediaType::PNG)
    history = [CNC::Message.user([CNC::UserContent.text("look"), CNC::UserContent.new(CNC::UserContent::Kind::Image, image: image)])]
    [{CND::ZAI, "glm-4.6", false}, {CND::ZAI, "glm-4.5v", true}, {CND::MOONSHOT, "kimi-k2-0905-preview", false}, {CND::MOONSHOT, "kimi-k2.6", true}, {CND::MINIMAX, "MiniMax-M2", false}, {CND::MINIMAX, "MiniMax-M3", true}, {CND::XIAOMIMIMO, "mimo-v2-flash", false}, {CND::XIAOMIMIMO, "mimo-v2.5", true}, {CND::OPENROUTER, "z-ai/glm-4.6", false}, {CND::OPENROUTER, "moonshotai/kimi-k2-0905", false}, {CND::OPENROUTER, "minimax/minimax-m2", false}, {CND::OPENROUTER, "xiaomi/mimo-v2-flash", false}, {CND::OPENROUTER, "deepseek/deepseek-chat-v3.1", false}, {CND::OPENROUTER, "z-ai/glm-4.5v", true}].each do |(dialect, model, images)|
      CNH.sent(CNH.wire(dialect, model), history).to_json.includes?("image_url").should eq(images), "#{dialect.name}/#{model}"
    end
  end

  it "accepts object content, null call indices and numeric call ids" do
    wire = CNH.wire(CND::OPENAI, "gpt-4.1-mini")
    frames = [CNH.chunk(JSON.parse(%q({"role":"assistant","content":{"type":"text","text":"looking"}}))), CNH.chunk(JSON.parse(%q({"tool_calls":[{"index":null,"id":42,"type":"function","function":{"name":"add","arguments":"{\"x\":1}"}}]})), "tool_calls"), "[DONE]"]
    response = CNH.decode(wire, frames, true)
    response.choice.map(&.kind.to_s).should eq(%w[Text ToolCall])
    response.choice[0].text.try(&.text).should eq("looking")
    response.choice[1].tool_call.try(&.id).should eq("42")
    response.choice[1].tool_call.try(&.function.arguments_value).should eq(JSON.parse(%q({"x":1})))
  end

  it "uses an audio transcript as text and replays only its id to the same model" do
    wire = CNH.wire(CND::OPENAI, "gpt-4o-audio-preview")
    whole = CNH.whole(JSON.parse(%q({"role":"assistant","content":null,"audio":{"id":"audio_1","transcript":"hello there","data":"UklG","expires_at":1}})))
    frames = [CNH.chunk(JSON.parse(%q({"role":"assistant","content":null,"audio":{"id":"audio_1","transcript":"hello "}}))), CNH.chunk(JSON.parse(%q({"audio":{"transcript":"there","data":"UklG","expires_at":1}})), "stop"), "[DONE]"]
    [CNH.decode(wire, [whole]), CNH.decode(wire, frames, true)].each do |response|
      response.choice.size.should eq(1)
      response.choice[0].text.try(&.text).should eq("hello there")
      response.choice[0].native_item.should eq(JSON.parse(%q({"audio":{"id":"audio_1"}})))
      history = [CNC::Message.user("hi"), CNH.turn(response)]
      CNH.sent(wire, history)["messages"][1].should eq(JSON.parse(%q({"role":"assistant","content":"hello there","audio":{"id":"audio_1"}})))
      CNH.sent(CNH.wire(CND::OPENAI, "gpt-4.1-mini"), history)["messages"][1].should eq(JSON.parse(%q({"role":"assistant","content":"hello there"})))
    end
  end

  it "keeps an edited reasoning block under the field it arrived in" do
    [{CND::DEEPSEEK, "deepseek-reasoner", "call_0"}, {CND::MOONSHOT, "kimi-k2-thinking", "functions.f:0"}].each do |(dialect, model, id)|
      wire = CNH.wire(dialect, model)
      message = JSON.parse({"role" => "assistant", "content" => "", "reasoning_content" => "plan", "tool_calls" => [{"id" => id, "type" => "function", "function" => {"name" => "f", "arguments" => "{}"}}]}.to_json)
      response = CNH.decode(wire, [CNH.whole(message, "tool_calls")])
      turn = JSON.parse(CNH.turn(response).to_json)
      turn["content"].as_a.each do |block|
        block["content"].as_a[0]["content"].as_h["text"] = JSON::Any.new("plan (edited)") if block["type"].as_s == "reasoning"
      end
      body = CNH.sent(wire, [CNC::Message.user("q"), CNC::Message.from_json(turn.to_json), CNH.result(id)])
      body["messages"][1]["reasoning_content"].should eq("plan (edited)")
    end
  end

  it "keeps edited custom input and custom tools across models" do
    wire = CNH.wire(CND::OPENAI, "gpt-5.2")
    message = JSON.parse(%q({"role":"assistant","tool_calls":[{"id":"call_c","type":"custom","custom":{"name":"grep","input":"rig"}}]}))
    response = CNH.decode(wire, [CNH.whole(message, "tool_calls")])
    stored = JSON.parse(CNH.turn(response).to_json)
    stored["content"][0]["function"]["arguments"].as_h["input"] = JSON::Any.new("rig2")
    same = CNH.sent(wire, [CNC::Message.user("q"), CNC::Message.from_json(stored.to_json), CNH.result("call_c", "grep", "found")])
    same["messages"][1]["tool_calls"][0].should eq(JSON.parse(%q({"type":"custom","id":"call_c","custom":{"name":"grep","input":"rig2"}})))
    params = JSON.parse(%q({"tools":[{"type":"custom","custom":{"name":"grep","description":"search"}}]}))
    other = CNH.sent(CNH.wire(CND::OPENAI, "gpt-5.4"), [CNC::Message.user("q"), CNH.turn(response), CNH.result("call_c", "grep", "found")], params)
    other["messages"][1]["tool_calls"][0].should eq(message["tool_calls"][0])
  end

  it "reads a typeless text part as text without replaying its fields" do
    wire = CNH.wire
    response = CNH.decode(wire, [CNH.whole(JSON.parse(%q({"role":"assistant","content":[{"text":"hello"}]})))])
    response.text.should eq("hello")
    assistant = CNH.sent(wire, [CNC::Message.user("q"), CNH.turn(response)])["messages"][1]
    assistant["content"].should eq("hello")
    assistant.as_h.has_key?("text").should be_false
  end

  it "selects the required empty reasoning field by model and endpoint" do
    call = CNC::AssistantContent.tool_call("call_0", "f", JSON.parse("{}"))
    history = [CNC::Message.user("q"), CNC::Message.assistant(CNC::AssistantMessage.new([call])), CNH.result("call_0")]
    deepseek = Crig::Providers::OpenAI::OpenAIConfig.with_key(CND::OPENAI, "key").with_base_url("https://api.deepseek.com").chat("deepseek-reasoner")
    wires = [deepseek, CNH.wire(CND::DEEPSEEK, "deepseek-reasoner"), CNH.wire(CND::XIAOMIMIMO, "mimo-v2.5"), CNH.wire(CND::MOONSHOT, "kimi-k3"), CNH.wire(CND::OPENAI, "accounts/fireworks/models/kimi-k3"), CNH.wire(CND::OPENROUTER, "moonshotai/kimi-k2.6"), CNH.wire(CND::OPENROUTER, "moonshotai/kimi-k3"), CNH.wire(CND::VENICE, "kimi-k3"), CNH.wire(CND::OLLAMA, "kimi-k3"), CNH.wire(CND::TOGETHER, "moonshotai/kimi-k2.6")]
    wires.each { |wire| CNH.sent(wire, history)["messages"][1]["reasoning_content"].should eq("") }
    [CNH.wire, CNH.wire(CND::MOONSHOT, "kimi-k2.6")].each { |wire| CNH.sent(wire, history)["messages"][1].as_h.has_key?("reasoning_content").should be_false }
  end

  it "splits whole indexless and idless calls after their arguments complete" do
    wire = CNH.wire
    frames = [CNH.chunk(JSON.parse(%q({"role":"assistant"}))), CNH.chunk(JSON.parse(%q({"tool_calls":[{"type":"function","function":{"name":"f","arguments":"{\"q\":"}}]}))), CNH.chunk(JSON.parse(%q({"tool_calls":[{"function":{"arguments":"\"a\"}"}}]}))), CNH.chunk(JSON.parse(%q({"tool_calls":[{"type":"function","function":{"name":"f","arguments":"{\"q\":\"b\"}"}}]}))), CNH.chunk(JSON.parse("{}"), "tool_calls"), "[DONE]"]
    response = CNH.decode(wire, frames, true)
    response.choice.compact_map(&.tool_call).map(&.function.arguments_value).should eq([JSON.parse(%q({"q":"a"})), JSON.parse(%q({"q":"b"}))])
  end
end
