require "../../../support/cohere_native"

private alias CRN = CohereNative

describe "Cohere native completion responses" do
  it "normalizes tool response identity, ordered thinking/text/calls and terminal facts" do
    message = JSON.parse(%({"role":"assistant","tool_plan":"I will look it up.","content":[{"type":"thinking","thinking":"think"},{"type":"text","text":"checking"}],"tool_calls":[{"id":"lookup_1","type":"function","function":{"name":"lookup","arguments":"{}"}}]}))
    response = CRN.decode([CRN.reply(message, "TOOL_CALL")])
    response.response_id.should eq("resp_1")
    response.finish_reason.try(&.kind.tool_calls?).should be_true
    response.choice.map(&.kind.to_s).should eq(%w[Reasoning Reasoning Text ToolCall])
    response.choice.first.reasoning.try(&.text).should eq("I will look it up.")
    response.tool_calls.first.id.wire.should eq("lookup_1")
    response.tool_calls.first.function.name.should eq("lookup")
  end

  it "maps the documented native finish reasons" do
    {"COMPLETE" => "stop", "STOP_SEQUENCE" => "stop", "MAX_TOKENS" => "length", "TOOL_CALL" => "tool_calls"}.each do |reason, expected|
      response = CRN.decode([CRN.reply(reason: reason)])
      response.finish_reason.try(&.to_wire).should eq(expected)
    end
  end

  it "fails unknown finish reasons unless explicitly accepted and retains the raw reason" do
    rejected = CRN.decode([CRN.reply(reason: "NEW_REASON")])
    rejected.stop.failure?.should be_true
    rejected.stop.reason.should_not(be_nil).should contain("NEW_REASON")
    request = CRN.request.accept_unknown_finish_reasons(true)
    response = CRN.decode([CRN.reply(reason: "NEW_REASON")], request: request)
    response.finish_reason.try(&.to_wire).should eq("NEW_REASON")
  end

  it "retains current citation payloads while projecting recognized source variants" do
    message = JSON.parse(%({"content":[{"type":"text","text":"Café."}],"citations":[{"start":0,"end":4,"text":"Café","sources":[{"type":"document","id":"doc","document":{"title":"Title"}},{"type":"tool","id":"call"},{"type":"future","id":"unknown"}]}]}))
    response = CRN.decode([CRN.reply(message)])
    text = response.choice.first.text.should_not be_nil
    text.cited(text.citations.first).should eq("Café")
    text.citations.first.span.try(&.end).should eq(5_u64)
    text.citations.first.sources.map(&.location.kind.to_s).should eq(%w[Document ToolOutput])
    text.citations.first.sources.first.title.should eq("Title")
    response.choice.first.native_item.try(&.["citations"]).should eq(message["citations"])
  end

  it "keeps unsupported or mismatched citations in the native item without inventing a canonical citation" do
    message = JSON.parse(%({"content":[{"type":"text","text":"answer"}],"citations":[{"start":0,"end":3,"text":"wrong","sources":[{"type":"document","id":"doc"}]}]}))
    response = CRN.decode([CRN.reply(message)])
    response.choice.first.text.try(&.citations.empty?).should be_true
    response.choice.first.native_item.try(&.["citations"]).should eq(message["citations"])
  end

  it "keeps unknown content and drops only non-object parts" do
    message = JSON.parse(%({"content":[null,1,{"type":"future","data":{"kept":true}},{"type":"text","text":"ok"}]}))
    response = CRN.decode([CRN.reply(message)])
    response.choice.size.should eq(2)
    response.choice.first.opaque.try(&.replay?).should be_true
    response.choice.first.opaque.try(&.item).should eq(message["content"][2])
  end
end
