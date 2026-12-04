require "../../../../support/gemini_interactions_native"

private alias IS = GeminiInteractionsNative

describe "native Interactions steps and retired issuer converters" do
  it "replays signed summary and signature-only thoughts only to their producing model" do
    [JSON.parse(%({"type":"thought","signature":"sig","summary":[{"type":"text","text":"add them"}]})), JSON.parse(%({"type":"thought","signature":"sig"}))].each do |thought|
      response = IS.whole([thought])
      IS.replayed(response).should eq([thought])
      foreign = IS.replayed(response, "gemini-2.5-flash")
      foreign.to_json.should_not contain("signature")
      if thought.as_h.has_key?("summary")
        foreign.should eq([JSON.parse(%({"type":"model_output","content":[{"type":"text","text":"add them"}]}))])
      else
        foreign.should be_empty
      end
    end
  end

  it "rebuilds thoughts with a tagged summary" do
    request = IS.request([IS::C::Message.user("q"), IS::C::Message.from(IS::C::AssistantContent.reasoning("walk it through"))])
    IS.sent(request, prepare: false)["input"][1].should eq(JSON.parse(%({"type":"thought","summary":[{"type":"text","text":"walk it through"}]})))
  end

  it "makes thought, call and result top-level steps and preserves a complete round trip" do
    steps = JSON.parse(%([{"type":"thought","signature":"sig"},{"type":"model_output","content":[{"type":"text","text":"Adding."}]},{"type":"function_call","id":"fc_1","name":"add","arguments":{"x":17,"y":25}}])).as_a
    response = IS.whole(steps, "requires_action")
    call = response.tool_calls.first
    result = IS::C::Message.from(call.result([IS::C::ToolResultContent.json(JSON.parse(%({"sum":42})))]))
    request = IS.request([IS::C::Message.user("Add 17 and 25."), response.message.not_nil!, result])
    request.tools << IS::C::ToolDefinition.new("add", "add", JSON.parse("{}"))
    sent = IS.sent(request)["input"].as_a
    sent.map { |step| step["type"].as_s }.should eq(%w[user_input thought model_output function_call function_result])
    sent[1, 3].should eq(steps)
    sent[4].should eq(JSON.parse(%({"type":"function_result","name":"add","call_id":"fc_1","result":{"sum":42}})))
  end

  it "keeps echoed input opaque and nonreplayable while walking all model outputs" do
    response = IS.whole(JSON.parse(%([{"type":"user_input","content":[{"type":"text","text":"prompt"}]},{"type":"thought","signature":"signature-1"},{"type":"model_output","content":[{"type":"text","text":"one"},{"type":"text","text":"two"}]}])).as_a)
    response.choice.map(&.kind.to_s).should eq(%w[Opaque Reasoning Text Text])
    response.choice.first.opaque.not_nil!.replay?.should be_false
    IS.replayed(response).size.should eq(3)
  end
end
