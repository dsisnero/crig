require "../../../../spec_helper"

# DeepSeek's Chat Completions body rewrite (characterization of upstream
# `providers::openai::wire::chat::finalize_deepseek`, #2538; upstream
# exercises it through provider cassettes rather than a dedicated cell, apart
# from the reasoning contrast in
# `groq_replays_reasoning_turns_without_reasoning_content`). Content and
# tool-call fields now follow the shared native encoder. The pinned
# finalizer only drops forced choices while the merged model/thinking mode
# enables thinking; the public typed builder retains its separate old contract.
private def deepseek_wire : Crig::Providers::OpenAI::Wire::Chat::ChatWire
  chat_wire_config(provider: "deepseek", quirks: Crig::Providers::OpenAI::Wire::Chat::Quirks.deepseek)
    .chat("deepseek-v4-flash")
end

private def deepseek_body(encoded : Crig::Wire::Encoded) : JSON::Any
  bytes = encoded.body.bytes || raise "a chat request body is bytes"
  JSON.parse(String.new(bytes))
end

private def deepseek_assistant(*parts : Crig::Completion::AssistantContent) : Crig::Completion::Message
  Crig::Completion::Message.new(
    Crig::Completion::Message::Role::Assistant,
    Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).many(
      parts.map(&.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent))
    ),
  )
end

private def deepseek_history(*messages : Crig::Completion::Message) : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(chat_history: messages.to_a)
end

private def deepseek_tool : Crig::Completion::ToolDefinition
  Crig::Completion::ToolDefinition.new("lookup", "a tool", JSON.parse(%({"type":"object","properties":{}})))
end

describe "OpenAI Chat wire DeepSeek rewrite" do
  it "flattens assistant content parts without a separator" do
    request = deepseek_history(
      Crig::Completion::Message.user("hello"),
      deepseek_assistant(
        Crig::Completion::AssistantContent.text("Hello"),
        Crig::Completion::AssistantContent.text(" world"),
      ),
    )

    body = deepseek_body(deepseek_wire.encode(request, Crig::Wire::Mode::Unary))
    body["messages"].as_a[1]["content"].as_s.should eq("Hello world")
  end

  it "keeps user text parts as the pinned encoder produced them" do
    request = deepseek_history(
      Crig::Completion::Message.new(
        Crig::Completion::Message::Role::User,
        Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).many([
          Crig::Completion::UserContent.text("first")
            .as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
          Crig::Completion::UserContent.text("second")
            .as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
        ]),
      ),
    )

    body = deepseek_body(deepseek_wire.encode(request, Crig::Wire::Mode::Unary))
    body["messages"].as_a[0]["content"].should eq(JSON.parse(%([{"type":"text","text":"first"},{"type":"text","text":"second"}])))
  end

  it "leaves a mixed user content array alone so an unsupported part is rejected" do
    request = deepseek_history(
      Crig::Completion::Message.new(
        Crig::Completion::Message::Role::User,
        Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).many([
          Crig::Completion::UserContent.text("look")
            .as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
          Crig::Completion::UserContent.image_url("https://x.invalid/a.png")
            .as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
        ]),
      ),
    )

    body = deepseek_body(deepseek_wire.encode(request, Crig::Wire::Mode::Unary))
    body["messages"].as_a[0]["content"].as_a.map { |part| part["type"].as_s }.should eq(["text", "image_url"])
  end

  it "keeps a tool-call-only assistant turn without injecting content or indexes" do
    request = deepseek_history(
      Crig::Completion::Message.user("use a tool"),
      deepseek_assistant(
        Crig::Completion::AssistantContent.tool_call("call_1", "lookup", JSON.parse(%({"q":1}))),
      ),
    )

    body = deepseek_body(deepseek_wire.encode(request, Crig::Wire::Mode::Unary))
    assistant = body["messages"].as_a[1]
    assistant.should eq(JSON.parse(%({"role":"assistant","reasoning_content":"","tool_calls":[{"id":"call_1","type":"function","function":{"name":"lookup","arguments":"{\\"q\\":1}"}}]})))
  end

  it "suppresses a forced tool choice while thinking is on" do
    request = deepseek_history(Crig::Completion::Message.user("use a tool"))
    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: request.chat_history.to_a,
      tools: [deepseek_tool],
      tool_choice: Crig::Completion::ToolChoice.required,
    )

    body = deepseek_body(deepseek_wire.encode(request, Crig::Wire::Mode::Unary))
    body.as_h.has_key?("tool_choice").should be_false
  end

  it "keeps a forced tool choice when thinking is explicitly disabled" do
    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [Crig::Completion::Message.user("use a tool")],
      tools: [deepseek_tool],
      tool_choice: Crig::Completion::ToolChoice.required,
      additional_params: JSON.parse(%({"thinking":{"type":"disabled"}})),
    )

    body = deepseek_body(deepseek_wire.encode(request, Crig::Wire::Mode::Unary))
    body["tool_choice"].as_s.should eq("required")
  end
end
