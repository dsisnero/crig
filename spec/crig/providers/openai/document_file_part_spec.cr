require "../../../spec_helper"

# Ported from the document cells of `providers/openai/completion/tests.rs`
# (upstream #2613).
private def convert_user_content(content : Array(Crig::Completion::UserContent))
  message = Crig::Completion::Message.new(
    Crig::Completion::Message::Role::User,
    content.map { |item| item.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent) },
  )
  Crig::Providers::OpenAI::Chat::Message.from_core_message(message)
end

private def document_content(data : Crig::Completion::DocumentSourceKind, media_type : Crig::Completion::DocumentMediaType?)
  Crig::Completion::UserContent.new(
    Crig::Completion::UserContent::Kind::Document,
    document: Crig::Completion::Document.new(data, media_type),
  )
end

private def first_part_value(content : Array(Crig::Completion::UserContent))
  messages = convert_user_content(content)
  messages.size.should eq(1)
  messages[0].user_content.not_nil!.to_a[0].to_json_value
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
    value["type"].as_s.should eq("text")
    value["text"].as_s.should eq("# Markdown")
  end

  it "rejects a URL PDF document" do
    expect_raises(Crig::Completion::CompletionError) do
      convert_user_content([document_content(Crig::Completion::DocumentSourceKind.url("https://example.com/x.pdf"), Crig::Completion::DocumentMediaType::PDF)])
    end
  end

  it "rejects a raw PDF document" do
    expect_raises(Crig::Completion::CompletionError) do
      convert_user_content([document_content(Crig::Completion::DocumentSourceKind.raw(Bytes[0x25, 0x50]), Crig::Completion::DocumentMediaType::PDF)])
    end
  end

  it "keeps text and a PDF in one user message as two parts" do
    messages = convert_user_content([
      Crig::Completion::UserContent.text("What is in this PDF?"),
      document_content(Crig::Completion::DocumentSourceKind.base64("JVBERi0K"), Crig::Completion::DocumentMediaType::PDF),
    ])
    messages.size.should eq(1)
    parts = messages[0].user_content.not_nil!.to_a
    parts.size.should eq(2)
    parts[0].kind.text?.should be_true
    parts[1].kind.file?.should be_true
  end

  it "deserializes a file content part from the wire" do
    raw = %({"role":"user","content":[{"type":"file","file":{"file_data":"data:application/pdf;base64,AAAA","filename":"x.pdf"}}]})
    message = Crig::Providers::OpenAI::Chat::Message.from_json_value(JSON.parse(raw))
    part = message.user_content.not_nil!.to_a[0]
    part.kind.file?.should be_true
    part.file.not_nil!.file_data.should eq("data:application/pdf;base64,AAAA")
    part.file.not_nil!.filename.should eq("x.pdf")
    part.file.not_nil!.file_id.should be_nil
  end
end
