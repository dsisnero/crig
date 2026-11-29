require "../../../../spec_helper"

# Ported from `providers/openai/completion/mod.rs`'s
# `assistant_content_to_messages` (upstream #2538) behind the OPENROUTER
# dialect's legacy `reasoning_details` quirk: a typed compatibility builder
# reasoning replays a signed turn as `reasoning_details` entries — id, index,
# signature and the encrypted blob — and folds it into `reasoning_content`
# only where the dialect does not. These v0.43 assertions belong to the public
# typed builder, whose retirement is registered in Phases 8/11; the configured
# native wire replays provider items instead of manufacturing them from issuers.

private def details_body(history : Array(Crig::Completion::Message)) : JSON::Any
  request = Crig::Completion::Request::CompletionRequest.new(chat_history: history)
  params = Crig::Providers::OpenAI::Chat::OpenAIRequestParams.new(
    "openai/gpt-5.2", request, gateway: "openrouter",
    upstream_reasoning_issuer: true, reasoning_details: true,
  )
  Crig::Providers::OpenAI::Chat::CompletionRequest.from_openai_request_params(params).to_json_value
end

private def details_assistant(*parts : Crig::Completion::AssistantContent) : Crig::Completion::Message
  Crig::Completion::Message.new(
    Crig::Completion::Message::Role::Assistant,
    parts.map(&.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)).to_a,
  )
end

private def signed_reasoning(issuer : String = "openrouter") : Crig::Completion::AssistantContent
  reasoning = Crig::Completion::Reasoning.new(
    [
      Crig::Completion::ReasoningContent.text("considered", "sig-1"),
      Crig::Completion::ReasoningContent.summary("a summary"),
      Crig::Completion::ReasoningContent.encrypted("enc_blob"),
    ],
    "rs_1",
  )
  Crig::Completion::AssistantContent.new(
    Crig::Completion::AssistantContent::Kind::Reasoning,
    reasoning: reasoning,
    reasoning_issuer: Crig::Completion::Issuer.new(issuer),
  )
end

describe "OpenAI Chat typed compatibility structured reasoning replay (v0.43)" do
  it "replays signed reasoning as indexed details instead of display text" do
    body = details_body([
      Crig::Completion::Message.user("probe"),
      details_assistant(Crig::Completion::AssistantContent.text("answered"), signed_reasoning),
    ])

    assistant = body["messages"].as_a[1]
    assistant.as_h.has_key?("reasoning_content").should be_false

    details = assistant["reasoning_details"].as_a
    details.size.should eq(3)
    details[0].should eq(JSON.parse(
      %({"type":"reasoning.text","id":"rs_1","format":null,"index":0,"text":"considered","signature":"sig-1"})
    ))
    details[1]["type"].as_s.should eq("reasoning.summary")
    details[1]["index"].as_i.should eq(1)
    details[1]["summary"].as_s.should eq("a summary")
    details[2]["type"].as_s.should eq("reasoning.encrypted")
    details[2]["index"].as_i.should eq(2)
    details[2]["data"].as_s.should eq("enc_blob")
  end

  it "keeps a legacy OpenRouter details-only turn while OpenAI drops foreign redacted reasoning" do
    details_only = details_body([details_assistant(signed_reasoning)])
    turn = details_only["messages"].as_a[0]
    turn["reasoning_details"].as_a.size.should eq(3)

    wire = chat_wire_config.chat("gpt-4.1-nano")
    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [details_assistant(Crig::Completion::AssistantContent.text("answered"), signed_reasoning("openai"))],
    )
    request = Crig::Operation::Completion.new.prepare(request, wire.describe)
    plain = wire.encode(request, Crig::Wire::Mode::Unary)
    folded = JSON.parse(String.new(plain.body.bytes.not_nil!))["messages"].as_a[0]
    folded.should eq(JSON.parse(%({"role":"assistant","content":"answered"})))
    folded.as_h.has_key?("reasoning_details").should be_false
  end
end
