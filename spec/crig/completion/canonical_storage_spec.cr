require "../../spec_helper"

private alias CS = Crig::Completion

describe "pinned canonical storage adoption" do
  it "stores reasoning as text and optional redaction, without legacy arrays" do
    JSON.parse(CS::AssistantContent.reasoning("plan").to_json).should eq(JSON.parse(%({"type":"reasoning","text":"plan"})))
  end

  it "stores a call identity as the tagged provider variant" do
    call = CS::ToolCall.from_wire("call_1", CS::ToolFunction.new("add", JSON.parse("{}")))
    JSON.parse(call.to_json)["id"].should eq(JSON.parse(%({"provider":"call_1"})))
  end

  it "keeps provider metadata out of canonical text storage" do
    text = CS::Text.from_json(%({"text":"answer","additional_params":{"provider_secret":"old"}}))
    JSON.parse(text.to_json).should eq(JSON.parse(%({"text":"answer"})))
  end

  it "requires text when loading stored text" do
    expect_raises(Exception) { CS::Text.from_json("{}") }
  end

  it "stores response provenance once in origin with no parallel legacy fields" do
    response = CS::CompletionResponse(JSON::Any).new([CS::AssistantContent.text("answer")], CS::Usage.new, JSON.parse("{}"), provider: "openai", model: "requested", response_id: "resp_1", finish_reason: CS::FinishReason.from_wire("stop"))
    body = JSON.parse(response.to_json)
    body.as_h.keys.sort.should eq(%w[choice usage origin finish_reason raw].sort)
    body["origin"].should eq(JSON.parse(%({"api":"openai","provider":"openai","model":"requested","response_id":"resp_1","response_model":"requested"})))
  end
  it "drops obsolete image metadata when loading canonical image storage" do
    stored = %({"data":{"type":"url","value":"https://example.com/image.png"},"additional_params":{"secret":"old"}})
    image = CS::Image.from_json(stored)
    JSON.parse(image.to_json).should eq(JSON.parse(%({"data":{"type":"url","value":"https://example.com/image.png"}})))
  end

  it "stores an assistant turn without a legacy message id" do
    message = CS::Message.from_json(%({"role":"assistant","id":"old","content":[{"type":"text","text":"answer"}]}))
    JSON.parse(message.to_json).should eq(JSON.parse(%({"role":"assistant","content":[{"type":"text","text":"answer"}]})))
  end

  it "requires choice, usage, origin and raw when loading a stored response" do
    complete = JSON.parse(%({"choice":[],"usage":{},"origin":{"api":"chat","provider":"openai","model":"requested"},"raw":null}))
    complete.as_h.keys.each do |key|
      incomplete = JSON.parse(complete.to_json)
      incomplete.as_h.delete(key)
      expect_raises(Exception) { CS.erased_response(incomplete) }
    end
    CS.erased_response(complete).raw.raw.should be_nil
  end

  it "normalizes empty response identifiers inside origin" do
    stored = JSON.parse(%({"choice":[],"usage":{},"origin":{"api":"chat","provider":"openai","model":"requested","response_id":"","response_model":""},"provider_request_id":"","raw":{}}))
    response = CS.erased_response(stored)
    response.origin.response_id.should be_nil
    response.origin.response_model.should be_nil
    response.provider_request_id.should be_nil
  end
end
