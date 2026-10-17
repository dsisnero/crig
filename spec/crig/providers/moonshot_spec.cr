require "../../spec_helper"

describe Crig::Providers::Moonshot do
  it "preserves assistant reasoning alongside a replayed tool call" do
    assistant = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::Assistant,
      Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).many([
        Crig::Completion::AssistantContent.reasoning("tool planning", Crig::Completion::Issuer.new("moonshot")).as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
        Crig::Completion::AssistantContent.tool_call("call_1", "lookup", JSON.parse(%({}))).as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
      ])
    )
    request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("Continue.")
      .message(assistant)
      .build

    payload = Crig::Providers::Moonshot::MoonshotCompletionRequest
      .from_request("kimi-k2-thinking", request)
      .to_json_value

    payload["messages"].as_a.first["reasoning_content"].as_s.should eq("tool planning")
  end

  it "joins replayed reasoning blocks with newlines" do
    assistant = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::Assistant,
      Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).many([
        Crig::Completion::AssistantContent.reasoning("first thought", Crig::Completion::Issuer.new("moonshot")).as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
        Crig::Completion::AssistantContent.reasoning("second thought", Crig::Completion::Issuer.new("moonshot")).as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
        Crig::Completion::AssistantContent.text("done").as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
      ])
    )
    request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("Continue.")
      .message(assistant)
      .build

    payload = Crig::Providers::Moonshot::MoonshotCompletionRequest
      .from_request("kimi-k2-thinking", request)
      .to_json_value

    payload["messages"].as_a.first["reasoning_content"].as_s.should eq("first thought\nsecond thought")
  end

  it "coerces required tool choice and appends the vendor steering user turn" do
    request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("Use a tool.")
      .tool_choice(Crig::Completion::ToolChoice.required)
      .build

    payload = Crig::Providers::Moonshot::MoonshotCompletionRequest
      .from_request(Crig::Providers::Moonshot::KIMI_K3, request)
      .to_json_value

    payload["tool_choice"].as_s.should eq("auto")
    payload["messages"].as_a.last.should eq(JSON.parse(%({
      "role":"user","content":"Please select a tool to handle the current issue."
    })))
  end

  it "rejects forcing a specific tool with Moonshot's provider error" do
    request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("Use a tool.")
      .tool_choice(Crig::Completion::ToolChoice.specific(["lookup"]))
      .build

    expect_raises(Crig::Completion::CompletionError, /Moonshot does not support forcing a specific tool/) do
      Crig::Providers::Moonshot::MoonshotCompletionRequest
        .from_request(Crig::Providers::Moonshot::KIMI_K3, request)
    end
  end
end
