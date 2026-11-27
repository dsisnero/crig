require "../../spec_helper"

# A conversation persisted and restored (upstream `completion::message::Message`,
# which derives serde as a role-tagged enum, #2578): the shape a host stores, and
# the one reasoning provenance has to survive. Every part keeps its id, its
# signature and the issuer that sealed it, so a resumed run replays to the same
# service the reasoning came from.
private def round_trip_reasoning(issuer : String? = "anthropic") : Crig::Completion::AssistantContent
  Crig::Completion::AssistantContent.new(
    Crig::Completion::AssistantContent::Kind::Reasoning,
    reasoning: Crig::Completion::Reasoning.new(
      [Crig::Completion::ReasoningContent.text("weigh the two orders", "sig-think-1")],
      "rs_1",
    ),
    reasoning_issuer: issuer.try { |name| Crig::Completion::Issuer.new(name) },
  )
end

private def round_trip_tool_call : Crig::Completion::AssistantContent
  Crig::Completion::AssistantContent.tool_call_with_call_id(
    "fc_1",
    "call_1",
    "lookup_order",
    JSON.parse(%({"order_id":"A-1"})),
  )
end

private def round_trip_conversation : Array(Crig::Completion::Message)
  [
    Crig::Completion::Message.system("You are a support agent."),
    Crig::Completion::Message.user("Where is order A-1?"),
    Crig::Completion::Message.new(
      Crig::Completion::Message::Role::Assistant,
      [round_trip_reasoning, round_trip_tool_call]
        .map(&.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)),
      "msg_1",
    ),
    Crig::Completion::Message.tool_result_with_call_id("fc_1", "call_1", "shipped"),
    Crig::Completion::Message.assistant("It shipped yesterday."),
  ]
end

private def round_trip_restore(messages : Array(Crig::Completion::Message)) : Array(Crig::Completion::Message)
  Array(Crig::Completion::Message).from_json(messages.to_json)
end

describe "a persisted Gemini-agnostic conversation" do
  it "writes the role-tagged shape a host stores" do
    messages = round_trip_conversation
    stored = JSON.parse(messages.to_json)

    # A system message's text is the bare string the shape states.
    stored[0]["role"].as_s.should eq("system")
    stored[0]["content"].as_s.should eq("You are a support agent.")
    stored[1]["role"].as_s.should eq("user")
    stored[1]["content"].as_a.first["type"].as_s.should eq("text")
    # A non-null legacy id still round-trips; v0.44 omits absent ids. Every
    # part keeps its tag until its metadata readers migrate with replay.
    stored[2]["role"].as_s.should eq("assistant")
    stored[2]["id"].as_s.should eq("msg_1")
    stored[2]["content"].as_a.map(&.["type"].as_s).should eq(["reasoning", "toolcall"])
    stored[4].as_h.has_key?("id").should be_false
  end

  it "restores without losing a call, a signature, or an issuer" do
    messages = round_trip_conversation
    restored = round_trip_restore(messages)

    # Nothing dropped, nothing added: the stored form is the same document.
    restored.to_json.should eq(messages.to_json)

    assistant = restored[2].content[0].as(Crig::Completion::AssistantContent)
    assistant.reasoning_issuer.not_nil!.name.should eq("anthropic")
    assistant.reasoning.not_nil!.first_signature.should eq("sig-think-1")
    assistant.reasoning.not_nil!.id.should eq("rs_1")

    call = restored[2].content[1].as(Crig::Completion::AssistantContent)
    call.tool_call.not_nil!.id.should eq("fc_1")
    call.tool_call.not_nil!.wire_call_id.should eq("call_1")
    call.tool_call.not_nil!.function.name.should eq("lookup_order")

    result = restored[3].content[0].as(Crig::Completion::UserContent)
    result.tool_result.not_nil!.call_id.should eq("call_1")
    restored[2].id.should eq("msg_1")
  end

  it "still replays only the reasoning its issuer allows after a restore" do
    messages = round_trip_conversation
    restored = round_trip_restore(messages)

    request = Crig::Completion::Request::CompletionRequest.new(chat_history: restored, max_tokens: 256)
    encoded = Crig::Providers::Anthropic::AnthropicCompletionRequest.from_params(
      Crig::Providers::Anthropic::AnthropicRequestParams.new("claude-sonnet-4-5", request),
    ).to_json_value
    # The turn that carried the reasoning: the system message is hoisted out of
    # the history and the tool result follows it.
    assistant = encoded["messages"].as_a[1]
    assistant["content"].as_a.map(&.["type"].as_s).should eq(["thinking", "tool_use"])
    assistant["content"].as_a[0]["signature"].as_s.should eq("sig-think-1")
    # A call's one wire identity is its id (the port's legacy call id rides
    # beside it for the providers that need it).
    assistant["content"].as_a[1]["id"].as_s.should eq("fc_1")
  end

  it "drops reasoning sealed to another service, persisted or not" do
    messages = round_trip_conversation
    # The same turn, with its reasoning sealed to a service Anthropic did not
    # issue: persistence must not launder provenance.
    foreign = messages.dup
    foreign[2] = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::Assistant,
      [round_trip_reasoning("gemini"), round_trip_tool_call]
        .map(&.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)),
      "msg_1",
    )
    restored = round_trip_restore(foreign)
    restored[2].content[0].as(Crig::Completion::AssistantContent).reasoning_issuer.not_nil!.name.should eq("gemini")

    request = Crig::Completion::Request::CompletionRequest.new(chat_history: restored, max_tokens: 256)
    encoded = Crig::Providers::Anthropic::AnthropicCompletionRequest.from_params(
      Crig::Providers::Anthropic::AnthropicRequestParams.new("claude-sonnet-4-5", request),
    ).to_json_value
    assistant = encoded["messages"].as_a[1]
    # Only the tool call reaches the wire; the foreign reasoning is gone.
    assistant["content"].as_a.map(&.["type"].as_s).should eq(["tool_use"])
  end

  it "keeps a session's ids and model label across a store and restore" do
    stored = RoundTripSession.new(
      run_id: Crig::RunId.from_raw(42_i64).not_nil!,
      conversation_id: Crig::ConversationId.new("conv-7"),
      model: Crig::Completion::ModelRef.new("assistant"),
      messages: round_trip_conversation,
    )

    restored = RoundTripSession.from_json(stored.to_json)

    restored.run_id.should eq(stored.run_id)
    restored.conversation_id.should eq(stored.conversation_id)
    restored.model.should eq(stored.model)
    restored.messages.to_json.should eq(stored.messages.to_json)
    # A model reference is a label, not an object.
    JSON.parse(stored.to_json)["model"].as_s.should eq("assistant")
  end
end

describe "the v0.43 message document" do
  # Ported from `completion/message/tests.rs`'s `vec_content_serde` module: the
  # removed container serialized as a bare sequence, which is why the migration
  # to `Vec` changed no persisted history.
  it "writes a message's parts as a plain sequence" do
    message = Crig::Completion::Message.user("hi")

    JSON.parse(message.to_json).should eq(
      JSON.parse(%({"role":"user","content":[{"type":"text","text":"hi"}]})),
    )
  end

  it "round-trips a message byte for byte" do
    message = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::Assistant,
      [Crig::Completion::AssistantContent.text("hello")]
        .map(&.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)),
      "msg_1",
    )

    encoded = message.to_json
    re_encoded = Crig::Completion::Message.from_json(encoded).to_json

    re_encoded.should eq(encoded)
  end

  it "reads an empty content array, and writes it back" do
    # The request boundary rejects it when it is sent, not when it is stored.
    [
      %({"role":"user","content":[]}),
      %({"role":"assistant","content":[]}),
    ].each do |document|
      decoded = Crig::Completion::Message.from_json(document)
      decoded.content.should be_empty

      JSON.parse(decoded.to_json).should eq(JSON.parse(document))
    end
  end
end

# What a host stores for one session: its ids, the model label it resolves to,
# and the conversation so far.
private struct RoundTripSession
  include JSON::Serializable

  getter run_id : Crig::RunId
  getter conversation_id : Crig::ConversationId
  getter model : Crig::Completion::ModelRef
  getter messages : Array(Crig::Completion::Message)

  def initialize(
    @run_id : Crig::RunId,
    @conversation_id : Crig::ConversationId,
    @model : Crig::Completion::ModelRef,
    @messages : Array(Crig::Completion::Message),
  )
  end
end
