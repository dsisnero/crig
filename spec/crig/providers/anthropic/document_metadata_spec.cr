require "../../../support/anthropic_native"

describe "native document metadata" do
  it "round-trips generic document metadata and citation configuration into Messages" do
    document = Crig::Completion::Document.new(Crig::Completion::DocumentSourceKind.string("Hello"), Crig::Completion::DocumentMediaType::TXT,
      additional_params: JSON.parse(%({"title":"Doc1","context":"ctx","citations":{"enabled":true}})))
    message = Crig::Completion::Message.user([Crig::Completion::UserContent.new(Crig::Completion::UserContent::Kind::Document, document: document)])
    stored = Crig::Completion::Message.from_json(message.to_json)
    restored = stored.content.first.as(Crig::Completion::UserContent).document.not_nil!
    restored.additional_params.should eq(document.additional_params)
    body = AnthropicNative.sent(Crig::Completion::Request::CompletionRequest.new(chat_history: [stored], max_tokens: 32))
    item = body["messages"][0]["content"][0]
    item["title"].as_s.should eq("Doc1")
    item["context"].as_s.should eq("ctx")
    item["citations"]["enabled"].as_bool.should be_true
    item["source"]["data"].as_s.should eq("Hello")
  end
end
