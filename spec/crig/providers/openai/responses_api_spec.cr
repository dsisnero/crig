require "../../../spec_helper"

describe Crig::Providers::OpenAI::ResponsesToolDefinition do
  it "builds hosted tool helpers and preserves hosted config" do
    web_search = Crig::Providers::OpenAI::ResponsesToolDefinition.web_search
      .with_config("user_location", JSON.parse(%({"type":"approximate","city":"Denver"})))

    web_search.kind.should eq("web_search")
    web_search.strict?.should be_false
    web_search.to_json_value["user_location"]["city"].as_s.should eq("Denver")

    file_search = Crig::Providers::OpenAI::ResponsesToolDefinition.file_search
    computer_use = Crig::Providers::OpenAI::ResponsesToolDefinition.computer_use

    file_search.kind.should eq("file_search")
    computer_use.kind.should eq("computer_use")
  end
end

describe Crig::Providers::OpenAI::ResponsesCompletionModel do
  it "serializes specific tool choices as Responses selectors" do
    model = Crig::Providers::OpenAI::ResponsesCompletionModel.new(Crig::Providers::OpenAI::Client.new("test-key"), "gpt")
    request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("Hi")
      .tool_choice(Crig::Completion::ToolChoice.specific(["weather"]))
      .build

    model.create_completion_request(request).to_json_value["tool_choice"].to_json.should eq(%({"type":"function","name":"weather"}))
  end

  it "serializes multiple specific tools as required allowed tools" do
    model = Crig::Providers::OpenAI::ResponsesCompletionModel.new(Crig::Providers::OpenAI::Client.new("test-key"), "gpt")
    request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("Hi")
      .tool_choice(Crig::Completion::ToolChoice.specific(["add", "subtract"]))
      .build

    model.create_completion_request(request).to_json_value["tool_choice"].to_json.should eq(%({"type":"allowed_tools","mode":"required","tools":[{"type":"function","name":"add"},{"type":"function","name":"subtract"}]}))
  end

  it "rejects an empty specific tool choice" do
    model = Crig::Providers::OpenAI::ResponsesCompletionModel.new(Crig::Providers::OpenAI::Client.new("test-key"), "gpt")
    request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("Hi")
      .tool_choice(Crig::Completion::ToolChoice.specific([] of String))
      .build

    expect_raises(Crig::Completion::CompletionError, /at least one function name/) do
      model.create_completion_request(request)
    end
  end
end
