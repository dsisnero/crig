require "../../spec_helper"

private alias FR = Crig::Completion

describe FR::CompletionResponse do
  it "keeps reported errors above aborts and accepted unknown reasons" do
    response = FR::CompletionResponse(JSON::Any).new([FR::AssistantContent.text("partial")], FR::Usage.new, JSON::Any.new(nil), finish_reason: FR::FinishReason.from_wire("weird"))
    response.stop.should eq(FR::StopReason.error("Provider finish_reason: weird"))
    response = response.accept_unknown_finish_reasons(true)
    response.stop.should eq(FR::StopReason.stop)
    response.aborted = "cancelled"
    response.stop.should eq(FR::StopReason.aborted("cancelled"))
    response.error = "refused"
    response.stop.should eq(FR::StopReason.error("refused"))
    response.erased.stop.should eq(response.stop)
    FR.erased_response(JSON.parse(response.to_json)).stop.should eq(response.stop)
  end

  it "never accepts filtered content and distinguishes length from tool use" do
    content = FR::AssistantContent.tool_call("id", "lookup", JSON.parse("{}"))
    [
      {FR::FinishReason::Kind::ContentFilter, FR::StopReason.error("Provider finish_reason: content_filter")},
      {FR::FinishReason::Kind::Length, FR::StopReason.length},
      {FR::FinishReason::Kind::ToolCalls, FR::StopReason.tool_use},
    ].each do |kind, stop|
      response = FR::CompletionResponse(JSON::Any).new([content], FR::Usage.new, JSON::Any.new(nil), finish_reason: FR::FinishReason.new(kind)).accept_unknown_finish_reasons(true)
      response.stop.should eq(stop)
    end
  end

  it "keeps a head for empty replies and uses a tool-use stop when continued" do
    origin = FR::Origin.new("mock.api", "mock", "requested")
    response = FR::CompletionResponse(JSON::Any).new([] of FR::AssistantContent, FR::Usage.new, JSON::Any.new(nil), origin: origin)
    response.message.should be_nil
    response.head.origin.should eq(origin)
    response.head.content.should be_empty
    continuation = response.continued([FR::AssistantContent.text("changed")])
    continuation.origin.should eq(origin)
    continuation.stop.should eq(FR::StopReason.tool_use)
    continuation.content.should eq([FR::AssistantContent.text("changed")])
  end

  it "retains only native blocks owned by the original response when continued" do
    owned = FR::AssistantContent.text("owned").with_native(JSON.parse(%({"type":"owned"})))
    foreign = FR::AssistantContent.text("foreign").with_native(JSON.parse(%({"type":"foreign"})))
    response = FR::CompletionResponse(JSON::Any).new([owned], FR::Usage.new, JSON::Any.new(nil))
    continued = response.continued([owned, foreign])
    continued.content.first.should eq(owned)
    continued.content.last.should eq(foreign.canonical)
  end

  it "omits the unknown-finish choice when off and preserves it through request copies" do
    request = FR::Request::CompletionRequest.new(chat_history: [FR::Message.user("hi")])
    JSON.parse(request.to_json).as_h.has_key?("accept_unknown_finish_reasons").should be_false
    request = request.accept_unknown_finish_reasons(true)
    request.record_content_telemetry(true).accept_unknown_finish_reasons?.should be_true
    request.replayable_to(PreparedParity::Target.new).accept_unknown_finish_reasons?.should be_true
    response = FR::CompletionResponse(JSON::Any).new([] of FR::AssistantContent, FR::Usage.new, JSON::Any.new(nil))
    JSON.parse(response.to_json).as_h.has_key?("accepts_unknown_finish_reasons").should be_false
  end

  it "preserves requested provenance and failure policy when transport metadata is attached" do
    origin = FR::Origin.new("mock.api", "mock", "requested")
    origin.response_id = "reply"
    response = FR::CompletionResponse(JSON::Any).new(
      [FR::AssistantContent.text("partial")], FR::Usage.new, JSON.parse("{}"),
      origin: origin, error: "refused", aborted: "cancelled", accepts_unknown_finish_reasons: true,
    )
    copied = response.with_transport_metadata(HTTP::Headers{"x-request-id" => "request"}, "body").erased
    copied.origin.should eq(origin)
    copied.model.should be_nil
    copied.provider_request_id.should eq("request")
    copied.error.should eq("refused")
    copied.aborted.should eq("cancelled")
    copied.accepts_unknown_finish_reasons?.should be_true
    copied.stop.should eq(FR::StopReason.error("refused"))
  end
end
