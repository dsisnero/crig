require "../../spec_helper"

# A tool call's one identity and the result that answers it (ported from
# `completion/message/tests.rs`, upstream `completion/message/identity.rs` and
# `ToolCall::result`, #2613): a call carries the provider's id, or a fresh one
# rig issued; a result is built from the call it answers so the two can never
# drift; and a dual-identifier wire keeps its output-item id in its own slot.
private def identity_function(name : String = "add") : Crig::Completion::ToolFunction
  Crig::Completion::ToolFunction.new(name, JSON.parse("{}"))
end

describe "a tool call's identity (v0.43)" do
  it "carries the provider's id, or a fresh one rig issued" do
    provider = Crig::Completion::ToolCall.new("call_1", identity_function)
    provider.wire_call_id.should eq("call_1")
    provider.provider.should be_nil

    first = Crig::Completion::ToolCall.new("", identity_function)
    second = Crig::Completion::ToolCall.new("", identity_function)

    # An absent id is not an id: rig issues one, and the two differ.
    first.id.should_not be_empty
    first.id.should_not eq(second.id)
    first.provider.should be_nil
    second.provider.should be_nil
    first.wire_call_id.should eq(first.id)
  end

  it "keeps a dual-wire identity's output item in its own slot" do
    dual = Crig::Completion::ToolCall.from_dual_wire("fc_1", "call_1", identity_function)

    provider = dual.provider
    provider.should_not be_nil
    provider = provider.not_nil!
    provider.call_id.should eq("call_1")
    provider.item_id.should eq("fc_1")
    dual.wire_call_id.should eq("call_1")

    # An empty correlator is no provider identity at all.
    Crig::Completion::ToolCall.from_dual_wire("fc_1", "", identity_function).provider.should be_nil
  end

  it "round-trips a rig-issued id as local" do
    call = Crig::Completion::ToolCall.new("", identity_function)

    roundtrip = Crig::Completion::ToolCall.from_json(call.to_json)
    roundtrip.id.should eq(call.id)
    roundtrip.function.name.should eq("add")
    # The round trip never turns a rig-issued id into a provider's.
    roundtrip.provider.should be_nil
    roundtrip.wire_call_id.should eq(call.id)
  end

  it "refuses an empty tool name on the call side, as the result side does" do
    # A name is a `ToolName` on both sides, so neither a call nor the result that
    # answers it can name nothing.
    expect_raises(Crig::Completion::MessageError, /tool name cannot be empty/) do
      Crig::Completion::ToolFunction.new("", JSON.parse("{}"))
    end
    expect_raises(Crig::Completion::MessageError, /tool name cannot be empty/) do
      Crig::Completion::ToolResult.new("call-1", "", [Crig::Completion::ToolResultContent.text("ok")])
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
        %({"call":"call_1","name":"","content":[{"type":"text","text":"ok"}]}),
      )
    end
  end

  it "carries a streamed delta's identity without a placeholder call" do
    # A delta has no call yet: it carries the correlators the fragments are
    # keyed by. Upstream's delta content holds no `ToolFunction` at all, so the
    # port keeps no placeholder one (which is what let a nameless call exist).
    delta = Crig::StreamedAssistantContent(String).tool_call_delta(
      "call-1",
      "internal-1",
      Crig::ToolCallDeltaContent.delta("{\"x\":1}"),
    )

    delta.kind.tool_call_delta?.should be_true
    delta.tool_call.should be_nil
    delta.tool_call_id.should eq("call-1")
    delta.internal_call_id.should eq("internal-1")
    delta.content.not_nil!.value.should eq("{\"x\":1}")
  end

  it "refuses a legacy call id beside an id" do
    # Upstream's identity is a tagged enum, so the pre-v0.43 shape names nothing
    # that can be recovered: it fails to load (upstream
    # `legacy_call_id_key_cannot_recover_an_untagged_identity`).
    expect_raises(Crig::Completion::MessageError, /call_id/) do
      Crig::Completion::ToolCall.from_json(
        %({"id":"fc_123","call_id":"call_abc","function":{"name":"add","arguments":{"x":1}}}),
      )
    end
  end

  it "keeps a raw delta's id reachable without a call" do
    choice = Crig::RawStreamingChoice(String).tool_call_delta(
      "call-1",
      "internal-1",
      Crig::ToolCallDeltaContent.name("add"),
    )

    choice.kind.tool_call_delta?.should be_true
    choice.id.should eq("call-1")
    choice.tool_call.should be_nil
  end

  it "builds the result that answers it, under the same id and name" do
    call = Crig::Completion::ToolCall.new("call_1", identity_function)
    result = call.result([Crig::Completion::ToolResultContent.text("42")])

    result.call.should eq(call.id)
    result.name.should eq(call.function.name)
    result.content.first.text.not_nil!.text.should eq("42")
    result.wire_call_id.should eq(call.wire_call_id)

    # A provider-issued pair keeps its identity through the result too.
    shared = Crig::Completion::ToolCall.new(
      "generated",
      identity_function("lookup"),
      provider: Crig::Completion::ProviderCallId.new("call_shared", item_id: "fc_1"),
    )
    shared_result = shared.result([Crig::Completion::ToolResultContent.text("done")])
    shared_result.wire_call_id.should eq("call_shared")
    shared_result.provider.try(&.item_id).should eq("fc_1")
    shared_result.name.should eq("lookup")
  end
end
