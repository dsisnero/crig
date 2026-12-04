require "../../../../spec_helper"

private alias GNC = Crig::Completion

private def gn_wire(model = "gemini-3-flash-preview")
  Crig::Providers::Gemini::GeminiConfig.new("k").completion(model)
end

private def gn_turn(wire, blocks, model = wire.model, provider = Crig::Providers::Gemini::PROVIDER_NAME)
  GNC::Message.assistant(GNC::AssistantMessage.new(blocks, GNC::Origin.new("gemini.generate_content", provider, model), GNC::StopReason.stop))
end

private def gn_body(wire, history, params = JSON.parse("{}"), tools = [] of GNC::ToolDefinition, model = nil)
  request = GNC::Request::CompletionRequest.new(chat_history: history, tools: tools, additional_params: params, model: model)
  prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
  JSON.parse(String.new(wire.encode(prepared, Crig::Wire::Mode::Unary).body.bytes || raise "body"))
end

describe "Gemini native request encoding" do
  it "exposes the native GenerateContent replay contract on the configured descriptor" do
    target = gn_wire.describe.replay.should_not be_nil
    target.api.as_str.should eq("gemini.generate_content")
    target.provider.should eq(Crig::Providers::Gemini::PROVIDER_NAME)
    target.call_id_slot.should eq("/functionCall/id")
  end

  it "preserves complete native parts and unknown fields on same-model history" do
    wire = gn_wire
    item = JSON.parse(%({"text":"answer","thoughtSignature":"c2ln","future":1}))
    block = GNC::AssistantContent.text("answer").with_native(item)
    body = gn_body(wire, [GNC::Message.user("q"), gn_turn(wire, [block]), GNC::Message.user("next")])
    body["contents"][1]["parts"][0].should eq(item)
    item["thoughtSignature"].as_s.should eq("c2ln")
  end

  it "rebuilds stale, foreign and model-changed blocks without signatures" do
    wire = gn_wire
    item = JSON.parse(%({"text":"answer","thoughtSignature":"c2ln","future":1}))
    block = GNC::AssistantContent.text("answer").with_native(item)
    edited = block.text || raise "text"
    edited.text = "edited"
    stale = GNC::AssistantContent.new(GNC::AssistantContent::Kind::Text, text: edited)
    [gn_turn(wire, [stale]), gn_turn(wire, [block], "other"), gn_turn(wire, [block], wire.model, "other")].each do |turn|
      parts = gn_body(wire, [GNC::Message.user("q"), turn, GNC::Message.user("next")])["contents"][1]["parts"]
      parts[0].as_h.keys.should eq(["text"])
    end
  end

  it "rebuilds canonical reasoning, text and calls and omits redacted or blank reasoning" do
    ["gemini-2.5-flash", "gemini-3-flash-preview"].each do |model|
      wire = gn_wire(model)
      blocks = [GNC::AssistantContent.reasoning("why"), GNC::AssistantContent.reasoning(""), GNC::AssistantContent.new(GNC::AssistantContent::Kind::Reasoning, reasoning: GNC::Reasoning.new("", redacted: true)), GNC::AssistantContent.text("answer"), GNC::AssistantContent.tool_call("call-1", "lookup", JSON.parse(%({"q":1})))]
      request = GNC::Request::CompletionRequest.new(chat_history: [gn_turn(wire, blocks)])
      body = JSON.parse(String.new(wire.encode(request, Crig::Wire::Mode::Unary).body.bytes || raise "body"))
      parts = body["contents"][0]["parts"].as_a
      parts[0].should eq(JSON.parse(%({"thought":true,"text":"why"})))
      parts[1].should eq(JSON.parse(%({"text":"answer"})))
      parts.size.should eq(3)
      parts[2]["functionCall"]["id"]?.should eq(model.starts_with?("gemini-3") ? JSON::Any.new("call-1") : nil)
      parts[2]["thoughtSignature"]?.should eq(model.starts_with?("gemini-3") ? JSON::Any.new("skip_thought_signature_validator") : nil)
    end
  end

  it "drops invalid base64 native signatures while preserving every other field" do
    wire = gn_wire
    ["not base64!", "", "====", "a===", "abc"].each do |signature|
      item = JSON.parse({"text" => "a", "thoughtSignature" => signature, "extra" => 1}.to_json)
      body = gn_body(wire, [GNC::Message.user("q"), gn_turn(wire, [GNC::AssistantContent.text("a").with_native(item)]), GNC::Message.user("next")])
      body["contents"][1]["parts"].should eq(JSON.parse(%([{"text":"a","extra":1}])))
      item["thoughtSignature"].as_s.should eq(signature)
    end
  end

  it "drops only finished signatures and lets raw contents override the adjustment" do
    wire = gn_wire.with_thought_replay(Crig::Providers::Gemini::ThoughtReplay::CurrentTurn)
    signed = ->(text : String) { GNC::AssistantContent.text(text).with_native(JSON.parse({"text" => text, "thoughtSignature" => "c2ln", "extra" => 1}.to_json)) }
    history = [GNC::Message.user("one"), gn_turn(wire, [signed.call("first")]), GNC::Message.user("two"), gn_turn(wire, [signed.call("second")])]
    body = gn_body(wire, history)
    body["contents"][1]["parts"][0].should eq(JSON.parse(%({"text":"first","extra":1})))
    body["contents"][3]["parts"][0]["thoughtSignature"].as_s.should eq("c2ln")
    raw = JSON.parse(%({"contents":[{"role":"model","parts":[{"text":"raw","thoughtSignature":"raw"}]}]}))
    gn_body(wire, history, raw)["contents"].should eq(raw["contents"])
  end

  it "folds later system messages into the instruction and merges adjacent user content" do
    wire = gn_wire("gemini-2.5-flash")
    history = [GNC::Message.system("s0"), GNC::Message.user("a"), gn_turn(wire, [GNC::AssistantContent.text("ok")]), GNC::Message.user("b"), GNC::Message.system("later"), GNC::Message.user("c")]
    body = gn_body(wire, history)
    body["contents"].as_a.map { |content| content["role"].as_s }.should eq(%w[user model user])
    body["systemInstruction"].to_json.should contain("s0")
    body["systemInstruction"].to_json.should contain("later")
  end

  it "uses request model overrides for both call IDs and the endpoint" do
    wire = gn_wire("gemini-2.5-flash")
    block = GNC::AssistantContent.tool_call("a.b", "lookup", JSON.parse("{}"))
    call = block.tool_call || raise "call"
    result = GNC::UserContent.new(GNC::UserContent::Kind::ToolResult, tool_result: call.result([GNC::ToolResultContent.text("ok")]))
    tools = [GNC::ToolDefinition.new("lookup", "lookup", JSON.parse(%({"type":"object"})))]
    history = [GNC::Message.user("q"), gn_turn(wire, [block]), GNC::Message.user(result)]
    body = gn_body(wire, history, tools: tools, model: "gemini-3-pro-preview")
    body["contents"][1]["parts"][0]["functionCall"]["id"].as_s.should eq("a_b")
    body["contents"][2]["parts"][0]["functionResponse"]["id"].as_s.should eq("a_b")
    body = gn_body(gn_wire, history, tools: tools, model: "gemini-2.5-flash")
    body["contents"][1]["parts"][0]["functionCall"]["id"]?.should be_nil
    body["contents"][2]["parts"][0]["functionResponse"]["id"]?.should be_nil
  end

  it "keeps native call extensions and strips IDs for models that do not take them" do
    wire = gn_wire("gemini-2.5-flash")
    item = JSON.parse(%({"functionCall":{"id":"c1","name":"f","args":{},"extra":true},"thoughtSignature":"c2ln"}))
    block = GNC::AssistantContent.tool_call("c1", "f", JSON.parse("{}")).with_native(item)
    tools = [GNC::ToolDefinition.new("f", "f", JSON.parse(%({"type":"object"})))]
    body = gn_body(wire, [GNC::Message.user("q"), gn_turn(wire, [block])], tools: tools)
    part = body["contents"][1]["parts"][0]
    part["functionCall"]["extra"].as_bool.should be_true
    part["functionCall"]["id"]?.should be_nil
    item["functionCall"]["id"].as_s.should eq("c1")
  end

  it "uses cached declarations to retain calls without a duplicate tools field" do
    wire = gn_wire.with_cached_content("cachedContents/tools")
    block = GNC::AssistantContent.tool_call("call", "f", JSON.parse("{}"))
    body = gn_body(wire, [GNC::Message.user("q"), gn_turn(wire, [block])])
    body["contents"][1]["parts"][0]["functionCall"]["name"].as_s.should eq("f")
    body["cachedContent"].as_s.should eq("cachedContents/tools")
    body["tools"]?.should be_nil
  end

  it "merges typed config and raw fields last while preserving explicit null defaults" do
    request = GNC::Request::CompletionRequest.new(chat_history: [GNC::Message.user("q")], temperature: 0.5, max_tokens: 12, additional_params: JSON.parse(%({"generationConfig":{"temperature":0.9,"topP":0.8},"future":true})))
    wire = gn_wire
    prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
    body = JSON.parse(String.new(wire.encode(prepared, Crig::Wire::Mode::Unary).body.bytes || raise "body"))
    body["generationConfig"].should eq(JSON.parse(%({"temperature":0.9,"maxOutputTokens":12,"topP":0.8})))
    body["safetySettings"].raw.should be_nil
    body["toolConfig"].raw.should be_nil
    body["systemInstruction"].raw.should be_nil
    body["future"].as_bool.should be_true
    null_request = GNC::Request::CompletionRequest.new(chat_history: [GNC::Message.user("q")], temperature: 0.5, additional_params: JSON.parse(%({"generationConfig":null})))
    body = JSON.parse(String.new(wire.encode(null_request, Crig::Wire::Mode::Unary).body.bytes || raise "body"))
    body["generationConfig"]["temperature"].as_f.should eq(0.5)
  end

  it "rejects duplicate system instructions and malformed or conflicting cache handles" do
    wire = gn_wire
    %w[systemInstruction system_instruction].each do |key|
      params = JSON::Any.new({key => JSON.parse(%({"parts":[{"text":"raw"}]}))})
      expect_raises(Crig::EncodeError, /system instruction twice/) { gn_body(wire, [GNC::Message.system("typed"), GNC::Message.user("q")], params) }
      expect_raises(Crig::EncodeError, /cached content/) { gn_body(wire.with_cached_content("cachedContents/c"), [GNC::Message.user("q")], params) }
    end
    [JSON.parse(%({"cachedContent":null})), JSON.parse(%({"cached_content":123})), JSON.parse(%({"cachedContent":"bare"})), JSON.parse(%({"cachedContent":"cachedContents/a","cached_content":"cachedContents/b"}))].each do |params|
      expect_raises(Crig::EncodeError) { gn_body(wire, [GNC::Message.user("q")], params) }
    end
    gn_body(wire, [GNC::Message.user("q")], JSON.parse(%({"cached_content":"cachedContents/a"})))["cachedContent"].as_s.should eq("cachedContents/a")
  end

  it "rejects every final-body cache conflict including raw proto spellings" do
    wire = gn_wire.with_cached_content("cachedContents/c")
    [{"system_instruction" => JSON.parse(%({"parts":[]}))}, {"tools" => JSON.parse(%([{"function_declarations":[{"name":"f"}]}]))}, {"tool_config" => JSON.parse(%({"functionCallingConfig":{"mode":"AUTO"}}))}].each do |fields|
      expect_raises(Crig::EncodeError, /cached content/) { gn_body(wire, [GNC::Message.user("q")], JSON::Any.new(fields)) }
    end
    # Arrays are present even when empty, as the pinned cache validator reads them.
    expect_raises(Crig::EncodeError, /tools/) do
      gn_body(wire, [GNC::Message.user("q")], JSON.parse(%({"tools":[]})), [GNC::ToolDefinition.new("f", "f", JSON.parse("{}"))])
    end
    expect_raises(Crig::EncodeError, /twice/) { gn_body(wire, [GNC::Message.user("q")], JSON.parse(%({"cachedContent":"cachedContents/other"}))) }
  end

  it "serializes specific function choice and refuses a second raw choice" do
    wire = gn_wire
    request = GNC::Request::CompletionRequest.new(chat_history: [GNC::Message.user("q")], tool_choice: GNC::ToolChoice.specific(["f", "g"]))
    body = JSON.parse(String.new(wire.encode(request, Crig::Wire::Mode::Unary).body.bytes || raise "body"))
    body["toolConfig"].should eq(JSON.parse(%({"functionCallingConfig":{"mode":"ANY","allowed_function_names":["f","g"]}})))
    %w[toolConfig tool_config].each do |key|
      params = JSON::Any.new({key => JSON.parse("{}")})
      request = GNC::Request::CompletionRequest.new(chat_history: [GNC::Message.user("q")], tool_choice: GNC::ToolChoice.auto, additional_params: params)
      expect_raises(Crig::EncodeError, /tool choice twice/) { wire.encode(request, Crig::Wire::Mode::Unary) }
    end
  end

  it "skips an assistant turn that has no sendable parts" do
    wire = gn_wire
    history = [GNC::Message.user("q"), gn_turn(wire, [GNC::AssistantContent.reasoning("")]), GNC::Message.user("next")]
    contents = gn_body(wire, history)["contents"].as_a
    contents.size.should eq(1)
    contents.all? { |content| !content["parts"].as_a.empty? }.should be_true
  end

  it "spells local call IDs deterministically on both calls and results" do
    wire = gn_wire
    block = GNC::AssistantContent.tool_call("", "lookup", JSON.parse("{}"))
    call = block.tool_call || raise "call"
    result = GNC::UserContent.new(GNC::UserContent::Kind::ToolResult, tool_result: call.result([GNC::ToolResultContent.text("out")]))
    request = GNC::Request::CompletionRequest.new(chat_history: [gn_turn(wire, [block]), GNC::Message.user(result)])
    bodies = 2.times.map { JSON.parse(String.new(wire.encode(request, Crig::Wire::Mode::Unary).body.bytes || raise "body")) }.to_a
    bodies[0].should eq(bodies[1])
    bodies[0]["contents"][0]["parts"][0]["functionCall"]["id"].as_s.should eq("tool-0")
    bodies[0]["contents"][1]["parts"][0]["functionResponse"]["id"].as_s.should eq("tool-0")
  end

  it "preserves opaque native parts only on their originating model" do
    wire = gn_wire
    item = JSON.parse(%({"futureKind":{"code":"print(1)"},"thoughtSignature":"c2ln"}))
    opaque = GNC::AssistantContent.opaque(GNC::Opaque.new(item, true))
    history = [GNC::Message.user("q"), gn_turn(wire, [opaque]), GNC::Message.user("next")]
    gn_body(wire, history)["contents"][1]["parts"].should eq(JSON::Any.new([item]))
    gn_body(wire, history, model: "gemini-2.5-flash")["contents"].as_a.size.should eq(1)
  end

  it "skips failed partial turns without changing stored native content" do
    wire = gn_wire
    item = JSON.parse(%({"text":"partial","extra":true}))
    [GNC::StopReason.error("interrupted"), GNC::StopReason.aborted("cancelled")].each do |stop|
      turn = GNC::AssistantMessage.new([GNC::AssistantContent.text("partial").with_native(item)], GNC::Origin.new("gemini.generate_content", "foreign", "other"), stop)
      body = gn_body(wire, [GNC::Message.user("q"), GNC::Message.assistant(turn), GNC::Message.user("retry")])
      body["contents"].should eq(JSON.parse(%([{"role":"user","parts":[{"text":"q","thought":false},{"text":"retry","thought":false}]}])))
      turn.content[0].native_item.should eq(item)
    end
  end
end
