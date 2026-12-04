require "../../spec_helper"

describe Crig::Completion::Request::CompletionRequestBuilder do
  it "keeps provider tool definitions configurable" do
    definition = Crig::Completion::Request::ProviderToolDefinition.new("web_search")
      .with_config("user_location", JSON.parse(%({"city":"Denver"})))

    definition.kind.should eq("web_search")
    definition.to_json_value["user_location"]["city"].as_s.should eq("Denver")
  end

  it "tracks provider-hosted tools on the request and additional params payload" do
    hosted_tool = Crig::Completion::Request::ProviderToolDefinition.new("web_search")
      .with_config("user_location", JSON.parse(%({"city":"Denver"})))
    request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("Who are you?")
      .provider_tool(hosted_tool)
      .provider_tools([Crig::Completion::Request::ProviderToolDefinition.new("file_search")])
      .build

    request.provider_tools.map(&.kind).should eq(["web_search", "file_search"])
    request.additional_params.not_nil!["tools"].as_a.map { |entry| entry["type"].as_s }.should eq(["web_search", "file_search"])
  end

  it "carries the preamble as the leading system turn" do
    request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("Prompt")
      .preamble("System prompt")
      .message(Crig::Completion::Message.user("History"))
      .build

    # Upstream's preamble is a `Message::System` at the head of the history, not
    # a field (`completion/request/plain_value_tests.rs`).
    request.preamble.should be_nil
    history = request.chat_history.to_a
    history.size.should eq(3)
    history.first.role.system?.should be_true
    history.first.rag_text.should eq("System prompt")
    history[1].rag_text.should eq("History")
    history.last.rag_text.should eq("Prompt")
  end

  it "removes preamble when without_preamble is applied" do
    request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("Prompt")
      .preamble("System prompt")
      .without_preamble
      .build

    request.preamble.should be_nil
    request.chat_history.to_a.size.should eq(1)
    request.chat_history.to_a.first.rag_text.should eq("Prompt")
  end

  # upstream `completion/request/tests.rs`: sensitive content telemetry is off
  # by default and is never part of the request's wire form.
  it "keeps sensitive content telemetry off until explicitly enabled" do
    default_request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("Prompt").build
    default_request.record_telemetry_content.should be_false

    opted_in = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("Prompt")
      .record_content_telemetry(true)
      .build
    opted_in.record_telemetry_content.should be_true
  end

  it "carries the content-telemetry opt-in through later builder steps and a replay" do
    request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("Prompt")
      .record_content_telemetry(true)
      .model("m-1")
      .temperature(0.2)
      .build

    request.record_telemetry_content.should be_true

    target = Crig::Providers::OpenAI::OpenAIConfig.with_key(Crig::Providers::OpenAI::Wire::Dialects::OPENAI, "k")
      .with_base_url("https://example.invalid")
      .chat("m-1")
      .replay_target
    replay = request.replayable_to(target)
    replay.record_telemetry_content.should be_true
  end

  it "takes the leading system message, else the preamble, as the system instructions" do
    from_history = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("Prompt")
      .message(Crig::Completion::Message.system("Leading system"))
      .message(Crig::Completion::Message.user("History"))
      .build
    from_history.system_instructions.should eq("Leading system")

    from_preamble = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("Prompt")
      .preamble("Follow policy")
      .build
    from_preamble.system_instructions.should eq("Follow policy")

    Crig::Completion::Request::CompletionRequestBuilder.from_prompt("Prompt")
      .build.system_instructions.should be_nil
  end
end
