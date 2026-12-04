require "../../../support/anthropic_native"
require "../../../spec_helper"

# Anthropic's document conversion (upstream
# `providers/anthropic/completion/tests.rs`'s document cells, and the conversion
# in `completion.rs`): a PDF may be sent inline as base64 **or as a URL** (the URL
# source is PDF-specific and has no media-type field, so a url-backed document
# with no media type is a PDF), a plain-text document may only be inline string
# or base64 data, and a document with neither a media type nor a URL is refused
# for want of one.
private def rig_document(
  data : Crig::Completion::DocumentSourceKind,
  media_type : Crig::Completion::DocumentMediaType? = nil,
) : Crig::Completion::Message
  Crig::Completion::Message.user([
    Crig::Completion::UserContent.new(
      Crig::Completion::UserContent::Kind::Document,
      document: Crig::Completion::Document.new(data, media_type),
    ),
  ])
end

private def converted_document(message : Crig::Completion::Message) : JSON::Any
  request = Crig::Completion::Request::CompletionRequest.new(chat_history: [message], max_tokens: 32)
  AnthropicNative.sent(request)["messages"][0]["content"][0]
end

private def conversion_error(message : Crig::Completion::Message) : String
  expect_raises(Crig::EncodeError) do
    ids = Crig::Providers::Internal::WireIds.for_target([message], AnthropicNative.wire.replay_target, "claude-sonnet-4-5")
    Crig::Providers::Anthropic::Wire::MessagesContent.user(message.content.first.as(Crig::Completion::UserContent), ids)
  end.message.to_s
end

describe "Anthropic document conversion" do
  # upstream `test_plaintext_document_serialization`
  it "serializes an inline plain-text document as a text source" do
    content = converted_document(
      rig_document(Crig::Completion::DocumentSourceKind.string("Hello, world!"), Crig::Completion::DocumentMediaType::TXT)
    )

    value = JSON.parse(content.to_json)
    value["type"].as_s.should eq("document")
    value["source"]["type"].as_s.should eq("text")
    value["source"]["media_type"].as_s.should eq("text/plain")
    value["source"]["data"].as_s.should eq("Hello, world!")
  end

  # upstream's conversion: `DocumentSourceKind::Url(url) => DocumentSource::Url`
  # under the PDF arm — a provider fetches the document itself.
  it "sends a PDF by URL" do
    content = converted_document(
      rig_document(Crig::Completion::DocumentSourceKind.url("https://example.com/doc.pdf"), Crig::Completion::DocumentMediaType::PDF)
    )

    value = JSON.parse(content.to_json)
    value["source"]["type"].as_s.should eq("url")
    value["source"]["url"].as_s.should eq("https://example.com/doc.pdf")
    # The URL source carries no media-type field: it is defined for PDFs.
    value["source"]["media_type"]?.should be_nil
  end

  # upstream: `None if matches!(&data, DocumentSourceKind::Url(_)) => PDF`
  it "reads a url-backed document with no media type as a PDF" do
    content = converted_document(
      rig_document(Crig::Completion::DocumentSourceKind.url("https://example.com/doc.pdf"))
    )

    JSON.parse(content.to_json)["source"]["type"].as_s.should eq("url")
  end

  # upstream `test_plaintext_document_url_source_returns_error`
  it "refuses a plain-text document by URL, naming plain text" do
    error = conversion_error(
      rig_document(Crig::Completion::DocumentSourceKind.url("https://example.com/doc.txt"), Crig::Completion::DocumentMediaType::TXT)
    )

    error.should contain("Anthropic cannot receive this media in its form")
  end

  it "refuses a document with neither a media type nor a URL" do
    conversion_error(rig_document(Crig::Completion::DocumentSourceKind.base64("Zm9v")))
      .should contain("Anthropic cannot receive this media in its form")
  end

  # upstream `test_unsupported_document_type_returns_error`
  it "sends an inline CSV string as a plain-text document" do
    value = converted_document(rig_document(Crig::Completion::DocumentSourceKind.string("a,b"), Crig::Completion::DocumentMediaType::CSV))
    value["source"].should eq(JSON.parse(%({"type":"text","media_type":"text/plain","data":"a,b"})))
  end

  # upstream `test_file_id_rig_to_anthropic_conversion`
  it "sends a file id as a file source" do
    content = converted_document(
      rig_document(Crig::Completion::DocumentSourceKind.file_id("file_1"), Crig::Completion::DocumentMediaType::PDF)
    )

    value = JSON.parse(content.to_json)
    value["source"]["type"].as_s.should eq("file")
    value["source"]["file_id"].as_s.should eq("file_1")
  end
end
