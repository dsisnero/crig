require "../../../spec_helper"

# Ported from the document cells of `providers/openai/completion/tests.rs`
# (upstream #2613).
private def convert_user_content(content : Array(Crig::Completion::UserContent)) : Array(JSON::Any)
  message = Crig::Completion::Message.new(
    Crig::Completion::Message::Role::User,
    content.map { |item| item.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent) },
  )
  request = Crig::Completion::Request::CompletionRequest.new(chat_history: [message])
  body = openai_chat_body("gpt-4.1-nano", request)
  body["messages"].as_a
end

private def document_content(data : Crig::Completion::DocumentSourceKind, media_type : Crig::Completion::DocumentMediaType?)
  Crig::Completion::UserContent.new(
    Crig::Completion::UserContent::Kind::Document,
    document: Crig::Completion::Document.new(data, media_type),
  )
end

private def first_part_value(content : Array(Crig::Completion::UserContent)) : JSON::Any
  messages = convert_user_content(content)
  messages.size.should eq(1)
  body = messages[0]["content"]
  # A lone text part flattens to the message's string content.
  body.as_a? ? body.as_a[0] : body
end

describe "OpenAI Chat document file parts (v0.43)" do
  it "serializes a base64 PDF document as a file content part" do
    value = first_part_value([document_content(Crig::Completion::DocumentSourceKind.base64("JVBERi0xLjQK"), Crig::Completion::DocumentMediaType::PDF)])
    value["type"].as_s.should eq("file")
    value["file"]["file_data"].as_s.should eq("data:application/pdf;base64,JVBERi0xLjQK")
    value["file"]["filename"].as_s.should eq("document.pdf")
    value["file"]["file_id"]?.should be_nil
  end

  it "serializes a provider-side file id as a file content part" do
    value = first_part_value([document_content(Crig::Completion::DocumentSourceKind.file_id("file_abc"), nil)])
    value["type"].as_s.should eq("file")
    value["file"]["file_id"].as_s.should eq("file_abc")
    value["file"]["file_data"]?.should be_nil
  end

  it "keeps a non-PDF document as text" do
    value = first_part_value([document_content(Crig::Completion::DocumentSourceKind.string("# Markdown"), nil)])
    value.as_s.should eq("# Markdown")
  end

  it "omits a URL PDF this dialect cannot fetch, stating why" do
    value = first_part_value([document_content(Crig::Completion::DocumentSourceKind.url("https://example.com/x.pdf"), Crig::Completion::DocumentMediaType::PDF)])
    value.should eq(JSON.parse(%("(document omitted: the provider cannot receive it in this form)")))
  end

  it "carries a raw PDF's bytes as base64 data" do
    value = first_part_value([document_content(Crig::Completion::DocumentSourceKind.raw(Bytes[0x25, 0x50]), Crig::Completion::DocumentMediaType::PDF)])
    value["type"].as_s.should eq("file")
    value["file"]["file_data"].as_s.should start_with("data:application/pdf;base64,")
  end

  it "keeps text and a PDF in one user message as two parts" do
    messages = convert_user_content([
      Crig::Completion::UserContent.text("What is in this PDF?"),
      document_content(Crig::Completion::DocumentSourceKind.base64("JVBERi0K"), Crig::Completion::DocumentMediaType::PDF),
    ])
    messages.size.should eq(1)
    parts = messages[0]["content"].as_a
    parts.size.should eq(2)
    parts[0]["type"].as_s.should eq("text")
    parts[1]["type"].as_s.should eq("file")
  end
end
