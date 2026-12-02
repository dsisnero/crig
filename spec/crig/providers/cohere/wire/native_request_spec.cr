require "../../../../support/cohere_native"

private alias NR = CohereNative
private alias NC = Crig::Completion
private alias NO = NC::Options

describe "pinned Cohere native requests" do
  it "documents_are_sent_as_cohere_documents" do
    request = NR.request
    request.documents << NC::Request::Document.new("harbor-1", "Beacon amber-73 is at Dock Seven.", {"source" => "registry", "region" => "north"})
    request.documents << NC::Request::Document.new("", "Beacon violet-19 is at Dock Three.")
    path, body = NR.sent(request)
    path.should eq("/v2/chat")
    body["documents"].should eq(JSON.parse(%([{"id":"harbor-1","data":{"region":"north","source":"registry","text":"Beacon amber-73 is at Dock Seven."}},{"id":"doc_1","data":{"text":"Beacon violet-19 is at Dock Three."}}])))
    body["documents"][0]["data"].as_h.keys.should eq(%w[region source text])
  end

  it "request_settings_land_where_cohere_reads_them" do
    request = NC::Request::CompletionRequest.new(chat_history: NR.request.chat_history, tools: [NR.tool, NR.tool("other")], tool_choice: NC::ToolChoice.specific(["lookup"]),
      temperature: 0.2, max_tokens: 64_i64, output_schema: JSON.parse(%({"type":"object"})),
      additional_params: JSON.parse(%({"seed":7,"temperature":0.5,"tools":[{"type":"function","function":{"name":"raw","parameters":{}}}]})))
    wire = NR.wire.with_strict_tools
    prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
    body = JSON.parse(String.new(wire.encode(prepared, Crig::Wire::Mode::Unary).body.bytes || raise "body"))
    body["tools"].as_a.map { |tool| tool["function"]["name"].as_s }.should eq(%w[lookup raw])
    body["strict_tools"].as_bool.should be_true
    body["tool_choice"].as_s.should eq("REQUIRED")
    body["response_format"].should eq(JSON.parse(%({"type":"json_object","schema":{"type":"object"}})))
    body["temperature"].as_f.should eq(0.5)
    body["max_tokens"].as_i.should eq(64)
    body["seed"].as_i.should eq(7)
  end

  it "supports automatic, required and none and omits a toolless choice" do
    [{NC::ToolChoice.auto, nil}, {NC::ToolChoice.none, "NONE"}, {NC::ToolChoice.required, "REQUIRED"}].each do |choice, expected|
      request = NC::Request::CompletionRequest.new(chat_history: NR.request.chat_history, tools: [NR.tool], tool_choice: choice)
      NR.sent(request)[1]["tool_choice"]?.try(&.as_s).should eq(expected)
    end
    request = NC::Request::CompletionRequest.new(chat_history: NR.request.chat_history, tool_choice: NC::ToolChoice.required)
    NR.sent(request)[1]["tool_choice"]?.should be_nil
  end

  it "malformed_requests_are_rejected" do
    ["[1]", %({"tools":{"type":"function"}})].each do |params|
      request = NC::Request::CompletionRequest.new(chat_history: NR.request.chat_history, additional_params: JSON.parse(params))
      expect_raises(Crig::EncodeError) { NR.wire.native_api.encode(request, Crig::Wire::Mode::Unary) }
    end
    expect_raises(Crig::EncodeError) { NR.wire.native_api.encode(NC::Request::CompletionRequest.new(chat_history: [] of NC::Message), Crig::Wire::Mode::Unary) }
  end

  it "native_thinking_follows_the_catalog" do
    [{"command-a-plus-05-2026", NO::Reasoning.off}, {"command-a-reasoning-08-2025", NO::Reasoning.off}].each do |model, thinking|
      request = NC::Request::CompletionRequest.new(chat_history: NR.request.chat_history, options: NO::GenerationOptions.new(reasoning: thinking))
      wire = NR::W::NativeChat.new(NR::W::CohereConfig.new("key"), model)
      body = JSON.parse(String.new(wire.encode(request, Crig::Wire::Mode::Unary).body.bytes || raise "body"))
      body["thinking"].should eq(JSON.parse(%({"type":"disabled"})))
    end
    [NO::Reasoning.effort(NO::Effort::High), NO::Reasoning.budget(256)].each do |thinking|
      request = NC::Request::CompletionRequest.new(chat_history: NR.request.chat_history, options: NO::GenerationOptions.new(reasoning: thinking))
      wire = NR::W::NativeChat.new(NR::W::CohereConfig.new("key"), "command-r7b-12-2024")
      expect_raises(Crig::EncodeError, /reasoning/) { wire.encode(request, Crig::Wire::Mode::Unary) }
    end
  end

  it "compatibility_effort_follows_the_catalog" do
    ["command-a-reasoning-08-2025", "command-r7b-12-2024"].each do |model|
      request = NC::Request::CompletionRequest.new(chat_history: NR.request.chat_history, options: NO::GenerationOptions.new(reasoning: NO::Reasoning.effort(NO::Effort::High)))
      wire = NR::W::CohereConfig.new("key").completion(model)
      if model.includes?("reasoning")
        body = JSON.parse(String.new(wire.encode(request, Crig::Wire::Mode::Unary).body.bytes || raise "body"))
        body["reasoning_effort"].as_s.should eq("high")
      else
        expect_raises(Crig::EncodeError, /reasoning/) { wire.encode(request, Crig::Wire::Mode::Unary) }
      end
    end
  end

  it "the_routing_wire_routes_each_request" do
    wire = NR.wire(NR::W::ChatRoute::Auto)
    target = wire.replay_target
    target.api.as_str.should eq("openai.chat")
    target.route(NR.request).try(&.api.as_str).should eq("openai.chat")
    request = NR.request
    request.documents << NC::Request::Document.new("doc", "text")
    target.route(request).try(&.api.as_str).should eq("cohere.chat")
    wire.with_strict_tools.native_api.strict_tools?.should be_true
    wire.with_strict_tools.compatibility_api.strict_tools?.should be_true
  end
end

describe "Cohere native thinking and portable option boundaries" do
  it "enables high effort and budgets and uses the name rule only for unlisted models" do
    cases = [
      {"command-a-reasoning-08-2025", NO::Reasoning.effort(NO::Effort::High), %({"type":"enabled"})},
      {"command-a-reasoning-08-2025", NO::Reasoning.budget(256), %({"type":"enabled","token_budget":256})},
      {"command-z-reasoning-unlisted", NO::Reasoning.off, %({"type":"disabled"})},
      {"command-z-unlisted", NO::Reasoning.effort(NO::Effort::High), %({"type":"enabled"})},
    ]
    cases.each do |model, reasoning, expected|
      request = NC::Request::CompletionRequest.new(chat_history: NR.request.chat_history, options: NO::GenerationOptions.new(reasoning: reasoning))
      wire = NR::W::NativeChat.new(NR::W::CohereConfig.new("key"), model)
      body = JSON.parse(String.new(wire.encode(request, Crig::Wire::Mode::Unary).body.bytes || raise "body"))
      body["thinking"].should eq(JSON.parse(expected))
    end
    request = NC::Request::CompletionRequest.new(chat_history: NR.request.chat_history, options: NO::GenerationOptions.new(reasoning: NO::Reasoning.off))
    NR.sent(request)[1]["thinking"]?.should be_nil
  end

  it "refuses unsupported sampling and stop bounds before transport and honors cache-none by omission" do
    [NO::GenerationOptions.new(top_p: 1.0), NO::GenerationOptions.new(stop: %w[a b c d e f])].each do |options|
      expect_raises(Crig::EncodeError) { NR.sent(NR.request.options(options)) }
    end
    request = NR.request.options(NO::GenerationOptions.new(cache: NO::CacheRetention::None))
    NR.sent(request)[1].to_json.should_not contain("cache")
  end
end

describe "Cohere original refusal diagnostics" do
  it "keeps the route-specific reasons for unsupported effort and budget" do
    native = NR::W::NativeChat.new(NR::W::CohereConfig.new("key"), "command-a-reasoning-08-2025")
    fields = NO::OptionFields.new(reasoning: NO::Reasoning.effort(NO::Effort::Low))
    native.map_options(NR.request, fields).reasoning.reason.should eq("Cohere takes thinking on or a token budget, not `low`")
    compatibility = NR.wire(NR::W::ChatRoute::Compatibility)
    compatibility.map_options(NR.request, fields).reasoning.reason.should eq("the Compatibility API takes only `none` and `high`")
    fields = NO::OptionFields.new(reasoning: NO::Reasoning.budget(256))
    compatibility.map_options(NR.request, fields).reasoning.reason.should eq("the Compatibility API takes no thinking budget")
  end
end
