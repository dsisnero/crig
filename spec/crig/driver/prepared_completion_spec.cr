require "../../spec_helper"

private alias CP = Crig::Completion
private alias PP = PreparedParity

describe "prepared completion requests and fold-owned provenance" do
  it "rejects a completion descriptor that names no replay target" do
    request = CP::Request::CompletionRequest.new(chat_history: [CP::Message.user("hi")])
    expect_raises(Crig::ProviderError, "completion wire `missing` names no replay target") do
      Crig::Operation::Completion.new.prepare(request, Crig::Wire::Descriptor.new("missing"))
    end
  end

  it "resolves legacy instructions and hosted tools before binding context without changing the caller" do
    wire = PP::Wire.new
    options = CP::Options::ProviderOptions.from_json(%({"prepared":{"*":{"tools":[{"type":"shared"}]},"prepared.api":{"tools":[{"type":"route"}]}}}))
    request = CP::Request::CompletionRequest.new(
      chat_history: [CP::Message.user("hi")], preamble: "instructions",
      provider_tools: [CP::Request::ProviderToolDefinition.new("web_search")],
      provider_options: options,
    )
    prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
    prepared.chat_history.first.should eq(CP::Message.system("instructions"))
    CP::History.raw_tools(prepared).should eq([JSON.parse(%({"type":"web_search"}))])
    prepared.provider_tools.should be_empty
    prepared.preamble.should be_nil
    request.provider_tools.size.should eq(1)
    request.additional_params.should be_nil
    request.chat_history.should eq([CP::Message.user("hi")])
    prepared.replayable_to(wire.target).should eq(prepared)
  end

  it "checks the routed target's option policy before encoding" do
    wire = PP::Wire.new
    wire.target.routed = PP::Target.new("routed.api", "routed-model")
    request = CP::Request::CompletionRequest.new(chat_history: [CP::Message.user("hi")], options: CP::Options::GenerationOptions.new.stop(["END"]))
    expect_raises(Crig::ProviderError) { PP.model(wire, "start", "hi", "end").call(request) }
    wire.encoded.should be_empty
  end

  it "uses the returned request for unary encoding and the fold's origin" do
    wire = PP::Wire.new
    request = CP::Request::CompletionRequest.new(chat_history: [CP::Message.user(CP::UserContent.image_url("https://example.invalid/image.png"))])
    response = PP.model(wire, "start", "answer", "end").call(request)
    sent = wire.encoded.first
    sent.model.should eq("target-model")
    sent.chat_history.should eq([CP::Message.user(CP::History::USER_IMAGE_OMITTED)])
    request.model.should be_nil
    request.chat_history.first.content.first.as(CP::UserContent).kind.image?.should be_true
    response.origin.api.as_str.should eq("prepared.api")
    response.origin.provider.should eq("prepared")
    response.origin.model.should eq("target-model")
    response.origin.response_model.should eq("reported-model")
    response.origin.response_id.should eq("response-1")
    response.origin.context.should eq(CP::History.context_of(sent, wire.target, "target-model"))
    response.message.try(&.origin).should eq(response.origin)
    response.message.try(&.stop).should eq(CP::StopReason.stop)
  end

  it "uses the same prepared request and origin on the streamed path" do
    wire = PP::Wire.new
    request = CP::Request::CompletionRequest.new(chat_history: [CP::Message.user("hi")], model: "override")
    response = PP.model(wire, "start", "answer", "end").stream(request).finish
    wire.encoded.first.model.should eq("override")
    response.origin.model.should eq("override")
    response.origin.response_model.should eq("reported-model")
    response.stop.should eq(CP::StopReason.stop)
  end

  it "records the routed API and preserves the requested model separately from the reply" do
    target = PP::Target.new
    target.routed = PP::Target.new("routed.api", "route-model")
    wire = PP::Wire.new(target)
    response = PP.model(wire, "start", "hi", "end").call(CP::Request::CompletionRequest.new(chat_history: [CP::Message.user("q")], model: "override"))
    response.origin.api.as_str.should eq("routed.api")
    response.origin.model.should eq("override")
    response.api.should eq("routed.api")
    erased = response.erased
    erased.origin.should eq(response.origin)
    erased.api.should eq("routed.api")
    restored = CP.erased_response(JSON.parse(response.to_json))
    restored.origin.should eq(response.origin)
  end

  it "validates history before and after adaptation without encoding" do
    wire = PP::Wire.new
    model = PP.model(wire, "start", "hi", "end")
    expect_raises(Crig::ProviderError, /empty chat history/) { model.call(CP::Request::CompletionRequest.new(chat_history: [] of CP::Message)) }
    opaque = CP::AssistantContent.opaque(CP::Opaque.new(JSON.parse(%({"type":"hosted"})), true))
    expect_raises(Crig::ProviderError, /empty chat history/) { model.call(CP::Request::CompletionRequest.new(chat_history: [CP::Message.from(opaque)])) }
    wire.encoded.should be_empty
  end

  it "fails a wire reply without a finish reason even when it has an answer" do
    wire = PP::Wire.new(finish: Crig::Operation::Finish.new)
    response = PP.model(wire, "start", "hi", "end").call(CP::Request::CompletionRequest.new(chat_history: [CP::Message.user("q")]))
    response.stop.failure?.should be_true
    response.error.should eq("the provider ended the reply without a finish reason")
  end

  it "carries unknown-finish policy from request to response and message" do
    [false, true].each do |accept|
      wire = PP::Wire.new(finish: Crig::Operation::Finish.new(reason: CP::FinishReason.from_wire("provider_specific")))
      request = CP::Request::CompletionRequest.new(chat_history: [CP::Message.user("q")], accept_unknown_finish_reasons: accept)
      response = PP.model(wire, "start", "hi", "end").call(request)
      response.accepts_unknown_finish_reasons?.should eq(accept)
      response.stop.failure?.should eq(!accept)
      response.message.try(&.stop).should eq(response.stop)
      history = [CP::Message.user("q"), response.message || raise("message")]
      CP::History.adapt(history, wire.target).any?(&.role.assistant?).should eq(accept)
      CP::Request::CompletionRequest.from_json(request.to_json).accept_unknown_finish_reasons?.should eq(accept)
      CP.erased_response(JSON.parse(response.to_json)).accepts_unknown_finish_reasons?.should eq(accept)
    end
  end

  it "records an unfinished partial abort while preserving a strict wire failure" do
    wire = PP::Wire.new
    request = CP::Request::CompletionRequest.new(chat_history: [CP::Message.user("q")])
    stream = PP.model(wire, "start", "hi", "end").stream(request)
    stream.next_item
    stream.next_item
    partial = stream.partial
    partial.origin.model.should eq("target-model")
    partial.stop.should eq(CP::StopReason.error("the provider ended the reply without a finish reason"))
    partial.aborted.should eq("the caller stopped reading before the provider ended the reply")
  end

  it "preserves replay targets when descriptor builders replace other fields" do
    target = PP::Target.new
    descriptor = Crig::Wire::Descriptor.new("prepared").replay(target).model("changed").api("changed.api").capabilities(Crig::Wire::Capabilities.new)
    descriptor.replay.should eq(target)
  end

  it "returns the original request for operations that do not prepare it" do
    WireSpecDocOp.new.prepare("request", WireSpecDocWire.new).should eq("request")
  end
end
