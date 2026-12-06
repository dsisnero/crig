require "../../spec_helper"

# A tool call's one identity and the result that answers it (ported from
# `completion/message/tests.rs`, `completion/message/identity.rs` and
# `ToolCall::result`, #2613): a call carries the provider's id, or a fresh one
# rig issued; a result is built from the call it answers so the two can never
# drift; and a dual-identifier wire keeps its output-item id in the provider
# item it was decoded from.
private def identity_function(name : String = "add") : Crig::Completion::ToolFunction
  Crig::Completion::ToolFunction.new(name, JSON.parse("{}"))
end

describe "a tool call's identity (v0.43)" do
  it "carries the provider's id, or a fresh one rig issued" do
    provider = Crig::Completion::ToolCall.from_wire("call_1", identity_function)
    provider.id.wire.should eq("call_1")
    provider.id.provider.try(&.as_str).should eq("call_1")

    first = Crig::Completion::ToolCall.from_wire("", identity_function)
    second = Crig::Completion::ToolCall.from_wire("", identity_function)

    # An absent id is not an id: rig issues one, and the two differ.
    first.id.wire.should_not be_empty
    first.id.should_not eq(second.id)
    first.id.local?.should be_true
    second.id.local?.should be_true
  end

  it "keeps a dual-wire identity's output item in its provider item" do
    block = Crig::Completion::AssistantContent.new(
      Crig::Completion::AssistantContent::Kind::ToolCall,
      tool_call: Crig::Completion::ToolCall.from_wire("call_1", identity_function),
    ).with_native(JSON.parse(%({"id":"fc_1"})))
    dual = block.tool_call.not_nil!

    dual.id.provider.try(&.as_str).should eq("call_1")
    block.native_item.not_nil!["id"].as_s.should eq("fc_1")
    dual.id.wire.should eq("call_1")

    # An empty correlator is no provider identity at all.
    Crig::Completion::ToolCall.from_wire("", identity_function).id.provider.should be_nil
  end

  it "round-trips a rig-issued id as local" do
    call = Crig::Completion::ToolCall.from_wire("", identity_function)

    roundtrip = Crig::Completion::ToolCall.from_json(call.to_json)
    roundtrip.id.should eq(call.id)
    roundtrip.function.name.should eq("add")
    # The round trip never turns a rig-issued id into a provider's.
    roundtrip.id.provider.should be_nil
    roundtrip.id.wire.should eq(call.id.wire)
  end

  it "refuses an empty tool name on the call side, as the result side does" do
    # A name is a `ToolName` on both sides, so neither a call nor the result that
    # answers it can name nothing.
    expect_raises(Crig::Completion::MessageError, /tool name cannot be empty/) do
      Crig::Completion::ToolFunction.new("", JSON.parse("{}"))
    end
    expect_raises(Crig::Completion::MessageError, /tool name cannot be empty/) do
      Crig::Completion::ToolResult.new(Crig::Completion::CallId.from_wire("call-1"), "", [Crig::Completion::ToolResultContent.text("ok")])
    end
  end

  it "refuses an empty tool name when a stored call or result decodes" do
    # Upstream's `ToolName` validates on deserialize too, so a transcript that
    # lost a name fails to load instead of carrying a nameless call.
    expect_raises(Crig::Completion::MessageError, /tool name cannot be empty/) do
      Crig::Completion::ToolFunction.from_json(%({"name":"","arguments":{"x":1}}))
    end
    expect_raises(Crig::Completion::MessageError, /tool name cannot be empty/) do
      Crig::Completion::ToolResult.from_json(
        %({"call":{"provider":"call_1"},"name":"","content":[{"type":"text","text":"ok"}]}),
      )
    end
  end

  it "carries a streamed fragment's part without a placeholder call" do
    # An argument fragment has no call yet: its part is the correlator the
    # fragments and the call's end are keyed by, and the event carries no
    # `ToolFunction` at all (which is what let a nameless call exist).
    fragment = Crig::Streaming::StreamEvent.arguments(SpecNative.part(1), %({"x":1}))

    fragment.event.arguments?.should be_true
    fragment.part.index.should eq(1)
    fragment.content.should be_nil
    fragment.json.should eq(%({"x":1}))
  end

  it "refuses a legacy call id beside an id" do
    # Upstream's identity is a tagged enum, so the pre-v0.43 shape names nothing
    # that can be recovered: it fails to load (upstream
    # `legacy_call_id_key_cannot_recover_an_untagged_identity`).
    expect_raises(Crig::Completion::MessageError, /tagged id/) do
      Crig::Completion::ToolCall.from_json(
        %({"id":"fc_123","call_id":"call_abc","function":{"name":"add","arguments":{"x":1}}}),
      )
    end
  end

  it "builds the result that answers it, under the same id and name" do
    call = Crig::Completion::ToolCall.from_wire("call_1", identity_function)
    result = call.result([Crig::Completion::ToolResultContent.text("42")])

    result.call.should eq(call.id)
    result.name.should eq(call.function.name)
    result.content.first.text.not_nil!.text.should eq("42")
    result.call.wire.should eq(call.id.wire)

    # A provider-issued pair keeps its identity through the result too.
    shared_block = Crig::Completion::AssistantContent.new(
      Crig::Completion::AssistantContent::Kind::ToolCall,
      tool_call: Crig::Completion::ToolCall.from_wire("call_shared", identity_function("lookup")),
    ).with_native(JSON.parse(%({"id":"fc_1"})))
    shared = shared_block.tool_call.not_nil!
    shared_result = shared.result([Crig::Completion::ToolResultContent.text("done")])
    shared_result.call.wire.should eq("call_shared")
    shared_block.native_item.try(&.["id"]).should eq("fc_1")
    shared_result.name.should eq("lookup")
  end
end
