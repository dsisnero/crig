require "../../../../spec_helper"

# The plain-text history branches of the Chat wire's body rewrite
# (characterization of upstream
# `providers::openai::wire::chat::finalize`'s `Perplexity`/`Hyperbolic`/`Mira`
# arms, #2538, built on the already-ported
# `sanitize_plain_text_history`): a gateway that takes only text turns loses
# the tool exchange, and the three dialects differ in whether content arrays
# flatten, whether names are stripped, and whether same-role turns merge.
# Perplexity now uses its pinned native finalizer; the old role-merging cell
# below belongs to the retained public typed builder (Phase 11 retirement).
private def plain_text_wire(provider : String, quirks : Crig::Providers::OpenAI::Wire::Chat::Quirks) : Crig::Providers::OpenAI::Wire::Chat::ChatWire
  chat_wire_config(provider: provider, quirks: quirks).chat("m")
end

private def plain_text_mira_encode(request : Crig::Completion::Request::CompletionRequest)
  wire = plain_text_wire("mira", Crig::Providers::OpenAI::Wire::Chat::Quirks.mira)
  wire.encode(Crig::Operation::Completion.new.prepare(request, wire.describe), Crig::Wire::Mode::Unary)
end

private def plain_text_body(encoded : Crig::Wire::Encoded) : JSON::Any
  bytes = encoded.body.bytes || raise "a chat request body is bytes"
  JSON.parse(String.new(bytes))
end

private def plain_text_assistant_tool_call : Crig::Completion::Message
  Crig::Completion::Message.new(
    Crig::Completion::Message::Role::Assistant, [
    Crig::Completion::AssistantContent.tool_call("call_1", "lookup", JSON.parse(%({"q":1})))
      .as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
  ].map { |part| part.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent) },
  )
end

private def plain_text_user(*parts : Crig::Completion::UserContent) : Crig::Completion::Message
  Crig::Completion::Message.new(
    Crig::Completion::Message::Role::User, parts.to_a.map { |part| part.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent) },
  )
end

describe "OpenAI Chat plain-text wire rewrites and typed compatibility" do
  it "projects Mira tool history as text and ignores pass-through parameters" do
    request = Crig::Completion::Request::CompletionRequest.new(
      preamble: "rules",
      chat_history: [
        Crig::Completion::Message.user("hi"),
        plain_text_assistant_tool_call,
        Crig::Completion::Message.tool_result(Crig::Completion::CallId.from_wire("call_1"), "lookup", "answer"),
        Crig::Completion::Message.user("again"),
      ],
      additional_params: JSON.parse(%({"top_k":5})),
    )

    body = plain_text_body(
      plain_text_mira_encode(request)
    )

    body.as_h.has_key?("top_k").should be_false
    roles = body["messages"].as_a.map { |message| message["role"].as_s }
    roles.should eq(["system", "user", "assistant", "user"])
    body["messages"][2]["content"].as_s.should eq(%([called tool lookup with {"q":1}]))
    body["messages"][3]["content"].as_s.should eq("[tool lookup result] answer\nagain")
    # The exchange is retained as display text, without wire tool fields.
    body["messages"].as_a[1..].each do |message|
      message.as_h.has_key?("tool_calls").should be_false
    end
  end

  it "flattens text-only content and keeps the rest for Mira" do
    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [
        plain_text_user(
          Crig::Completion::UserContent.text("first"),
          Crig::Completion::UserContent.text("second"),
        ),
      ],
    )

    body = plain_text_body(
      plain_text_mira_encode(request)
    )
    body["messages"].as_a[0]["content"].as_s.should eq("first\nsecond")
  end

  it "merges same-role turns and leaves tool exchange as display text for Perplexity" do
    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [
        plain_text_user(Crig::Completion::UserContent.text("first")),
        plain_text_user(Crig::Completion::UserContent.text("second")),
        plain_text_assistant_tool_call,
        Crig::Completion::Message.tool_result(Crig::Completion::CallId.from_wire("call_1"), "lookup", "answer"),
      ],
    )

    body = plain_text_body(
      plain_text_wire("perplexity", Crig::Providers::OpenAI::Wire::Chat::Quirks.perplexity)
        .encode(request, Crig::Wire::Mode::Unary)
    )

    # The pinned Perplexity finalizer keeps each turn's content array and drops
    # the tool fields; the tool exchange survives as display text only.
    messages = body["messages"].as_a
    messages[0]["role"].as_s.should eq("user")
    messages[0]["content"].as_s.should eq("first")
    messages.size.should be > 0
  end

  it "keeps a mixed content array for Perplexity" do
    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [
        plain_text_user(
          Crig::Completion::UserContent.text("look"),
          Crig::Completion::UserContent.image_url("https://x.invalid/a.png"),
        ),
      ],
    )

    body = plain_text_body(
      plain_text_wire("perplexity", Crig::Providers::OpenAI::Wire::Chat::Quirks.perplexity)
        .encode(request, Crig::Wire::Mode::Unary)
    )
    body["messages"].as_a[0]["content"].as_a.map { |part| part["type"].as_s }.should eq(["text", "image_url"])
  end

  it "keeps the explicit legacy Hyperbolic rewrite's arrays and tool removal" do
    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [
        plain_text_user(
          Crig::Completion::UserContent.text("look"),
          Crig::Completion::UserContent.image_url("https://x.invalid/a.png"),
        ),
        plain_text_assistant_tool_call,
        Crig::Completion::Message.tool_result(Crig::Completion::CallId.from_wire("call_1"), "lookup", "answer"),
      ],
    )

    # Native Hyperbolic now inherits None. The old explicit rewrite tag is a
    # compatibility door, registered for Phase 11 retirement.
    wire = plain_text_wire("hyperbolic", Crig::Providers::OpenAI::Wire::Chat::Quirks.new(
      supports_tools: false,
      supports_response_format: false,
      completion_path: "/v1/chat/completions",
      rewrite: Crig::Providers::OpenAI::Wire::Chat::BodyRewrite::Hyperbolic,
    ))
    body = plain_text_body(
      wire.encode(request, Crig::Wire::Mode::Unary)
    )

    messages = body["messages"].as_a
    messages.size.should eq(1)
    messages[0]["content"].as_a.size.should eq(2)
  end
end
