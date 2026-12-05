require "../../../../spec_helper"

# Upstream `providers/openai/wire/chat/request_tests.rs::user_parts_take_their_wire_shapes`:
# a user turn's parts take the shapes a dialect reads — a PDF as a file part
# with its data or the URL that names it, a file id where the dialect takes
# one, an image with `detail: auto` by default, a video by URL, and a string
# document as text on a dialect that takes no provider documents.
private alias PartsC = Crig::Completion
private alias PartsW = Crig::Providers::OpenAI::Wire

private def parts_body(dialect : PartsW::Dialect, model : String, content : Array(PartsC::UserContent)) : JSON::Any
  wire = Crig::Providers::OpenAI::OpenAIConfig.with_key(dialect, "key").chat(model)
  request = PartsC::Request::CompletionRequest.new(
    chat_history: [PartsC::Message.user(content)],
  )
  prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
  JSON.parse(String.new(wire.encode(prepared, Crig::Wire::Mode::Unary).body.bytes || raise "body"))
end

describe "Chat request user parts" do
  it "takes every part's wire shape on OpenRouter" do
    content = [
      PartsC::UserContent.text("look"),
      PartsC::UserContent.document_base64("JVBERi0xLjQK", PartsC::DocumentMediaType::PDF),
      PartsC::UserContent.document_url("https://example.com/x.pdf", PartsC::DocumentMediaType::PDF),
      PartsC::UserContent.document_file_id("file_abc"),
      PartsC::UserContent.image_base64("iVBORw0KGgo=", PartsC::ImageMediaType::PNG),
      PartsC::UserContent.video_url("https://example.com/v.mp4"),
    ]

    body = parts_body(PartsW::Dialects::OPENROUTER, "google/gemini-2.5-flash", content)

    body["messages"][0]["content"].should eq(JSON.parse(%([
      {"type": "text", "text": "look"},
      {"type": "file", "file": {"file_data": "data:application/pdf;base64,JVBERi0xLjQK",
          "filename": "document.pdf"}},
      {"type": "file", "file": {"file_data": "https://example.com/x.pdf",
          "filename": "document.pdf"}},
      {"type": "text", "text": "(document omitted: the provider cannot receive it in this form)"},
      {"type": "image_url", "image_url": {"url": "data:image/png;base64,iVBORw0KGgo=",
          "detail": "auto"}},
      {"type": "video_url", "video_url": {"url": "https://example.com/v.mp4"}}
    ])))
  end

  it "carries a file id where the dialect takes one" do
    content = [
      PartsC::UserContent.text("read"),
      PartsC::UserContent.document_file_id("file_abc"),
    ]

    body = parts_body(PartsW::Dialects::OPENAI, "gpt-4o", content)

    body["messages"][0]["content"][1]
      .should eq(JSON.parse(%({"type": "file", "file": {"file_id": "file_abc"}})))
  end
end
