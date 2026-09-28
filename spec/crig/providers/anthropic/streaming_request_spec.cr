require "../../../spec_helper"

module Crig::Providers::Anthropic
  describe "streaming request construction" do
    it "keeps documents after leading system messages" do
      request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("Prompt")
        .message(Crig::Completion::Message.system("System prompt"))
        .message(Crig::Completion::Message.assistant("Earlier assistant turn"))
        .message(Crig::Completion::Message.system("Mid-conversation instruction"))
        .document(Crig::Completion::Request::Document.new("doc1", "Document text."))
        .max_tokens(64_i64)
        .build

      payload = AnthropicCompletionRequest.from_params(
        AnthropicRequestParams.new(CLAUDE_OPUS_4_6, request),
      ).to_json_value

      payload["system"].as_a.map { |entry| entry["text"].as_s }.should eq(["System prompt", "Mid-conversation instruction"])
      messages = payload["messages"].as_a
      messages.size.should eq(3)
      messages[0]["role"].as_s.should eq("user")
      messages[0].to_json.should contain("<file id: doc1>")
      messages[1]["role"].as_s.should eq("assistant")
      messages[2]["role"].as_s.should eq("user")
    end
  end
end
