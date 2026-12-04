require "../../../../spec_helper"

private alias BaRC = Crig::Completion
private alias BaRW = Crig::Providers::OpenAI::Wire

# Every dialect whose chat quirks set no body rewrite and that is not one of the
# three adopter slices already characterized: the baseline, Z.AI's and Doubleword's
# chat quirks all differ only in rules this wire does not read, so one policy
# serves them all. The model each row names is the id its image rule decides on.
private BASELINE_ADOPTERS = [
  {dialect: BaRW::Dialects::TOGETHER, model: "meta-llama/Llama-4-Maverick-17B-128E-Instruct-FP8", images: true},
  {dialect: BaRW::Dialects::VENICE, model: "venice-uncensored", images: true},
  {dialect: BaRW::Dialects::DOUBLEWORD, model: "qwen3.5-397b", images: true},
  {dialect: BaRW::Dialects::COPILOT, model: "gpt-4o", images: true},
  {dialect: BaRW::Dialects::ZAI, model: "glm-4.6", images: false},
  {dialect: BaRW::Dialects::MINIMAX, model: "minimax-m2", images: false},
  {dialect: BaRW::Dialects::XIAOMIMIMO, model: "mimo-v2-flash", images: false},
]

private def baseline_wire(dialect : BaRW::Dialect, model : String) : BaRW::Chat::ChatWire
  Crig::Providers::OpenAI::OpenAIConfig.with_key(dialect, "key").chat(model)
end

private def baseline_body(
  dialect : BaRW::Dialect,
  model : String,
  history : Array(BaRC::Message),
) : JSON::Any
  wire = baseline_wire(dialect, model)
  tools = [BaRC::ToolDefinition.new("lookup", "look up", JSON.parse(%({"type":"object","properties":{}})))]
  request = BaRC::Request::CompletionRequest.new(chat_history: history, tools: tools)
  prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
  JSON.parse(String.new(wire.encode(prepared, Crig::Wire::Mode::Unary).body.bytes || raise "body"))
end

private def baseline_turn(name : String, model : String, content : Array(BaRC::AssistantContent)) : BaRC::Message
  BaRC::Message.assistant(BaRC::AssistantMessage.new(content, BaRC::Origin.new("openai.chat", name, model), BaRC::StopReason.stop))
end

describe "Chat baseline-quirks adopters" do
  it "attaches the one replay policy to every configured wire" do
    BASELINE_ADOPTERS.each do |entry|
      target = baseline_wire(entry[:dialect], entry[:model]).describe.replay || raise "#{entry[:dialect].name} names no replay target"
      target.api.as_str.should eq("openai.chat"), entry[:dialect].name
      target.provider.should eq(entry[:dialect].name)
      target.model.should eq(entry[:model])
      target.call_id_slot.should eq("/id")
    end
  end

  it "reads images by each dialect's pinned rule" do
    BASELINE_ADOPTERS.each do |entry|
      accepts = baseline_wire(entry[:dialect], entry[:model]).describe.replay || raise "target"
      accepts.accepts(entry[:model]).user_images?.should eq(entry[:images]), "#{entry[:dialect].name}/#{entry[:model]}"
    end
    # The vendor rules that disagree with the "reads them" default for other ids.
    zai = baseline_wire(BaRW::Dialects::ZAI, "glm-4.5v").describe.replay || raise "target"
    zai.accepts("glm-4.5v").user_images?.should be_true
    minimax = baseline_wire(BaRW::Dialects::MINIMAX, "minimax-m1").describe.replay || raise "target"
    minimax.accepts("minimax-m1").user_images?.should be_true
    mimo = baseline_wire(BaRW::Dialects::XIAOMIMIMO, "mimo-v2-omni").describe.replay || raise "target"
    mimo.accepts("mimo-v2-omni").user_images?.should be_true
  end

  it "keeps a whole foreign call id and pairs its result" do
    long = "toolu_01ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghij"
    BASELINE_ADOPTERS.each do |entry|
      call = BaRC::ToolCall.from_wire(long, BaRC::ToolFunction.new("lookup", JSON.parse(%({"q":1}))))
      block = BaRC::AssistantContent.new(BaRC::AssistantContent::Kind::ToolCall, tool_call: call)
      result = BaRC::UserContent.new(BaRC::UserContent::Kind::ToolResult, tool_result: call.result([BaRC::ToolResultContent.text("found")]))
      body = baseline_body(entry[:dialect], entry[:model], [
        BaRC::Message.user("q"),
        BaRC::Message.assistant(BaRC::AssistantMessage.new([block], BaRC::Origin.new("openai.chat", "other", entry[:model]), BaRC::StopReason.tool_use)),
        BaRC::Message.user([result]),
      ])
      body["messages"][1]["tool_calls"][0]["id"].should eq(JSON::Any.new(long)), entry[:dialect].name
      body["messages"][2]["tool_call_id"].should eq(JSON::Any.new(long)), entry[:dialect].name
    end
  end

  it "replays its own provider items and canonicalizes a foreign turn" do
    BASELINE_ADOPTERS.each do |entry|
      name = entry[:dialect].name
      model = entry[:model]
      reasoning = BaRC::AssistantContent.reasoning("plan").with_native(JSON.parse(%({"reasoning":"plan","reasoning_details":[{"signature":"signed"}]})))
      own = baseline_body(entry[:dialect], model, [BaRC::Message.user("q"), baseline_turn(name, model, [reasoning, BaRC::AssistantContent.text("answer")])])
      own["messages"][1].as_h.has_key?("reasoning_details").should be_true, name
      foreign = baseline_body(entry[:dialect], model, [BaRC::Message.user("q"), baseline_turn("other", model, [reasoning, BaRC::AssistantContent.text("answer")])])
      # Xiaomi MiMo's dialect quotes its reasoning field on every assistant
      # message, foreign turns included.
      quoted = name == "xiaomimimo" ? %(,"reasoning_content":"") : ""
      foreign["messages"][1].should eq(JSON.parse(%({"role":"assistant","content":"plananswer"#{quoted}}))), name
    end
  end

  it "writes Xiaomi MiMo's reasoning field onto an assistant message" do
    body = baseline_body(BaRW::Dialects::XIAOMIMIMO, "mimo-v2-flash", [
      BaRC::Message.user("q"),
      baseline_turn("xiaomimimo", "mimo-v2-flash", [BaRC::AssistantContent.text("answer")]),
    ])
    body["messages"][1].should eq(JSON.parse(%({"role":"assistant","content":"answer","reasoning_content":""})))
  end

  it "uses prepared replay through Copilot's actual unary and streamed drivers" do
    [false, true].each do |streaming|
      wire = baseline_wire(BaRW::Dialects::COPILOT, "gpt-4o")
      frame = %({"id":"reply","object":"chat.completion","model":"reported","choices":[{"index":0,"message":{"role":"assistant","content":"answer"},"finish_reason":"stop"}]})
      model = Crig::Driver::Model.new(wire, WireSpecStreamTransport.new(stream_frames(frame)))
      request = BaRC::Request::CompletionRequest.new(chat_history: [BaRC::Message.user("q")], model: "gpt-4o")
      response = streaming ? model.stream(request).finish : model.call(request)
      response.origin.api.as_str.should eq("openai.chat")
      response.origin.provider.should eq("copilot")
      response.origin.response_model.should eq("reported")
      response.message.try(&.origin).should eq(response.origin)
    end
  end
end
