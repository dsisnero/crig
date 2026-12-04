require "../../../spec_helper"

# Ported from `providers/openai/completion/tests.rs`
# `openai_chat_request_keeps_documents_after_system_messages` and
# `openai_chat_direct_request_keeps_documents_after_system_messages` (upstream #2613).
private def convert_chat(history : Array(Crig::Completion::Message), documents : Array(Crig::Completion::Request::Document)) : Array(JSON::Any)
  request = Crig::Completion::Request::CompletionRequest.new(history, documents: documents)
  openai_chat_body("gpt-4o-mini", request)["messages"].as_a
end

private def doc_part?(message : JSON::Any) : Bool
  message["role"].as_s == "user" &&
    message["content"].to_s.includes?("<file id: doc1>")
end

private def role_of(message : JSON::Any) : String
  message["role"].as_s
end

describe "OpenAI Chat document placement (v0.43)" do
  it "keeps documents after the leading system message" do
    history = [
      Crig::Completion::Message.system("System prompt"),
      Crig::Completion::Message.user("Earlier user turn"),
      Crig::Completion::Message.assistant("Earlier assistant turn"),
      Crig::Completion::Message.user("Prompt"),
    ]
    messages = convert_chat(history, [Crig::Completion::Request::Document.new("doc1", "Document text.")])

    # The document joins the first user turn after the system message, as the
    # pinned history adapter places normalized documents.
    messages.size.should eq(4)
    role_of(messages[0]).should eq("system")
    doc_part?(messages[1]).should be_true
    messages[1]["content"].to_s.should contain("Earlier user turn")
    role_of(messages[2]).should eq("assistant")
    messages[3]["content"].to_s.should contain("Prompt")
  end

  it "keeps documents after leading system messages and emits them once" do
    history = [
      Crig::Completion::Message.system("System prompt"),
      Crig::Completion::Message.assistant("Earlier assistant turn"),
      Crig::Completion::Message.system("Mid-conversation instruction"),
      Crig::Completion::Message.user("Prompt"),
    ]
    messages = convert_chat(history, [Crig::Completion::Request::Document.new("doc1", "Document text.")])

    messages.size.should eq(5)
    role_of(messages[0]).should eq("system")
    doc_part?(messages[1]).should be_true
    role_of(messages[2]).should eq("assistant")
    role_of(messages[3]).should eq("system")
    role_of(messages[4]).should eq("user")
    messages.count { |message| doc_part?(message) }.should eq(1)
  end
end
