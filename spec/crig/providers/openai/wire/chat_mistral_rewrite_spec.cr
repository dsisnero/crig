require "../../../../spec_helper"

# Mistral's Chat Completions body rewrite (ported from
# `providers/openai/wire/chat/tests.rs`'s
# `the_mistral_body_rebuilds_content_as_its_own_chunks`, upstream #2538):
# Mistral takes text-only content as a plain string and carries images,
# audio, documents and files as its own chunk array. Content it has no chunk
# for fails locally rather than reaching the API with the part removed — the
# rig#2290 bug where an attached image vanished and an ordinary completion
# answered a prompt the caller never sent.
private def mistral_wire : Crig::Providers::OpenAI::Wire::Chat::ChatWire
  Crig::Providers::OpenAI::Wire::Chat::ChatWire.new(
    provider: "mistral",
    model: "mistral-small-latest",
    quirks: Crig::Providers::OpenAI::Wire::Chat::Quirks.mistral,
  )
end

private def mistral_body(encoded : Crig::Wire::Encoded) : JSON::Any
  bytes = encoded.body.bytes || raise "a chat request body is bytes"
  JSON.parse(String.new(bytes))
end

private def mistral_prompt(*content : Crig::Completion::UserContent) : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(
    chat_history: [
      Crig::Completion::Message.new(
        Crig::Completion::Message::Role::User,
        Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).many(
          content.map(&.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent))
        ),
      ),
    ],
  )
end

describe "OpenAI Chat wire Mistral rewrite (v0.43)" do
  it "keeps text-only content as a plain string" do
    body = mistral_body(
      mistral_wire.encode(mistral_prompt(Crig::Completion::UserContent.text("just words")), Crig::Wire::Mode::Unary)
    )

    body["messages"][0]["content"].as_s.should eq("just words")
  end

  it "carries an image as Mistral's own chunk array" do
    request = mistral_prompt(
      Crig::Completion::UserContent.text("describe"),
      Crig::Completion::UserContent.image_url("https://x.invalid/a.png"),
    )

    body = mistral_body(mistral_wire.encode(request, Crig::Wire::Mode::Unary))
    parts = body["messages"][0]["content"].as_a
    parts.size.should eq(2)
    parts[0]["type"].as_s.should eq("text")
    parts[0]["text"].as_s.should eq("describe")
    parts[1]["type"].as_s.should eq("image_url")
    parts[1]["image_url"]["url"].as_s.should eq("https://x.invalid/a.png")
  end

  it "carries an inline document as Mistral's document_url chunk" do
    request = mistral_prompt(
      Crig::Completion::UserContent.new(
        Crig::Completion::UserContent::Kind::Document,
        document: Crig::Completion::Document.new(
          Crig::Completion::DocumentSourceKind.base64("ZGF0YQ=="),
          Crig::Completion::DocumentMediaType::PDF,
        ),
      ),
    )

    body = mistral_body(mistral_wire.encode(request, Crig::Wire::Mode::Unary))
    parts = body["messages"][0]["content"].as_a
    parts[0]["type"].as_s.should eq("document_url")
    parts[0].as_h.has_key?("document_url").should be_true
  end

  it "refuses content Mistral has no chunk for" do
    body = JSON.parse(%({
      "messages": [{
        "role": "user",
        "content": [{"type":"video_url","video_url":{"url":"https://x.invalid/a.mp4"}}]
      }]
    }))

    error = expect_raises(Crig::Completion::CompletionError) do
      Crig::Providers::OpenAI::Wire::Chat::MistralBody.apply(body)
    end
    error.message.to_s.should contain("Mistral cannot carry")
  end

  it "gives an assistant turn its schema fields and drops hidden reasoning" do
    history = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [
        Crig::Completion::Message.user("think first"),
        Crig::Completion::Message.new(
          Crig::Completion::Message::Role::Assistant,
          Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).many([
            Crig::Completion::AssistantContent.reasoning("private", Crig::Completion::Issuer.new("mistral"))
              .as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
            Crig::Completion::AssistantContent.text("visible")
              .as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
          ]),
        ),
      ],
    )

    body = mistral_body(mistral_wire.encode(history, Crig::Wire::Mode::Unary))
    assistant = body["messages"].as_a[1]
    assistant["content"].as_s.should eq("visible")
    assistant["prefix"].as_bool.should be_false
    assistant.as_h.has_key?("reasoning_content").should be_false
  end

  it "spells a forced tool choice the way Mistral does" do
    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [Crig::Completion::Message.user("use a tool")],
      tools: [
        Crig::Completion::ToolDefinition.new("lookup", "a tool", JSON.parse(%({"type":"object","properties":{}}))),
      ],
      tool_choice: Crig::Completion::ToolChoice.required,
    )

    body = mistral_body(mistral_wire.encode(request, Crig::Wire::Mode::Unary))
    body["tool_choice"].as_s.should eq("any")
  end

  it "relaxes a forced tool choice that rides beside a structured format" do
    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [Crig::Completion::Message.user("use a tool")],
      tools: [
        Crig::Completion::ToolDefinition.new("lookup", "a tool", JSON.parse(%({"type":"object","properties":{}}))),
      ],
      tool_choice: Crig::Completion::ToolChoice.required,
      # A raw format: an `output_schema` beside tools is deferred by the
      # shared conversion, while a caller-supplied one rides through.
      additional_params: JSON.parse(%({"response_format":{"type":"json_schema"}})),
    )

    body = mistral_body(mistral_wire.encode(request, Crig::Wire::Mode::Unary))
    body["response_format"]["type"].as_s.should eq("json_schema")
    body["tool_choice"].as_s.should eq("auto")
  end

  it "leaves the other dialects' content nesting alone" do
    request = mistral_prompt(Crig::Completion::UserContent.image_url("https://x.invalid/a.png"))

    body = mistral_body(
      Crig::Providers::OpenAI::Wire::Chat::ChatWire.new(provider: "openai", model: "gpt-4.1-nano")
        .encode(request, Crig::Wire::Mode::Unary)
    )
    body["messages"][0]["content"][0]["type"].as_s.should eq("image_url")
    body["messages"][0]["content"][0]["image_url"]["url"].as_s.should eq("https://x.invalid/a.png")
  end
end
