require "../../../spec_helper"

# Ported from `providers/openai/completion/tests.rs`
# `openai_chat_request_keeps_documents_after_system_messages` and
# `openai_chat_direct_request_keeps_documents_after_system_messages` (upstream #2613).
private def convert_chat(history : Array(Crig::Completion::Message), documents : Array(Crig::Completion::Request::Document))
  request = Crig::Completion::Request::CompletionRequest.new(history, documents: documents)
  params = Crig::Providers::OpenAI::Chat::OpenAIRequestParams.new("gpt-4o-mini", request)
  Crig::Providers::OpenAI::Chat::CompletionRequest.from_openai_request_params(params)
end

private def doc_part?(message : Crig::Providers::OpenAI::Chat::Message) : Bool
  message.kind.user? &&
    (message.user_content.try(&.to_a.any? { |content| (content.text || "").includes?("<file id: doc1>") }) || false)
end

private def text_of(message : Crig::Providers::OpenAI::Chat::Message) : String
  message.user_content.try(&.to_a.map { |content| content.text || "" }.join) || ""
end

describe "OpenAI Chat document placement (v0.43)" do
  it "keeps documents after the leading system message" do
    history = [
      Crig::Completion::Message.system("System prompt"),
      Crig::Completion::Message.user("Earlier user turn"),
      Crig::Completion::Message.assistant("Earlier assistant turn"),
      Crig::Completion::Message.user("Prompt"),
    ]
    messages = convert_chat(history, [Crig::Completion::Request::Document.new("doc1", "Document text.")]).messages

    messages.size.should eq(5)
    messages[0].kind.system?.should be_true
    doc_part?(messages[1]).should be_true
    text_of(messages[2]).should contain("Earlier user turn")
    messages[3].kind.assistant?.should be_true
    text_of(messages[4]).should contain("Prompt")
  end

  it "keeps documents after leading system messages and emits them once" do
    history = [
      Crig::Completion::Message.system("System prompt"),
      Crig::Completion::Message.assistant("Earlier assistant turn"),
      Crig::Completion::Message.system("Mid-conversation instruction"),
      Crig::Completion::Message.user("Prompt"),
    ]
    messages = convert_chat(history, [Crig::Completion::Request::Document.new("doc1", "Document text.")]).messages

    messages.size.should eq(5)
    messages[0].kind.system?.should be_true
    doc_part?(messages[1]).should be_true
    messages[2].kind.assistant?.should be_true
    messages[3].kind.system?.should be_true
    messages[4].kind.user?.should be_true
    messages.count { |message| doc_part?(message) }.should eq(1)
  end
end
