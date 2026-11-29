require "../../../../spec_helper"

private alias PdfC = Crig::Completion
private alias PdfW = Crig::Providers::OpenAI::Wire

describe "Chat native linked PDF user parts" do
  it "keeps text and PDF order while each fetching dialect uses its pinned file shape" do
    cases = [
      {PdfW::Dialects::OPENROUTER, "openai/gpt-5.2", JSON.parse(%({"type":"file","file":{"file_data":"https://example.invalid/document.pdf","filename":"document.pdf"}}))},
      {PdfW::Dialects::MISTRAL, "pixtral-large-latest", JSON.parse(%({"type":"document_url","document_url":"https://example.invalid/document.pdf","document_name":"document.pdf"}))},
    ]
    cases.each do |dialect, model, file|
      wire = Crig::Providers::OpenAI::OpenAIConfig.with_key(dialect, "key").chat(model)
      request = PdfC::Request::CompletionRequest.new(chat_history: [PdfC::Message.user([
        PdfC::UserContent.text("before"),
        PdfC::UserContent.document_url("https://example.invalid/document.pdf", PdfC::DocumentMediaType::PDF),
        PdfC::UserContent.text("after"),
      ])])
      prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
      body = JSON.parse(String.new(wire.encode(prepared, Crig::Wire::Mode::Unary).body.bytes || raise "body"))
      body["messages"][0].should eq(JSON.parse(%({"role":"user","content":[
        {"type":"text","text":"before"},#{file.to_json},{"type":"text","text":"after"}
      ]})))
    end
  end
end
