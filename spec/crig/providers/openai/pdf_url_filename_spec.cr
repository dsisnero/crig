require "../../../spec_helper"

module Crig::Providers::OpenAI
  describe "URL-backed PDF in Responses API" do
    it "omits filename for URL-backed PDF" do
      doc = Crig::Completion::UserContent.document_url("https://example.com/doc.pdf", Crig::Completion::DocumentMediaType::PDF)
      msg = Crig::Completion::Message.user(doc)
      items = InputItem.from_completion_message(msg)
      items.size.should eq(1)
      json = items.first.to_json_value
      content = json["input"]?.try(&.["content"]?.try(&.[0]?)) || json["content"]?.try(&.[0]?) || json
      content["type"].as_s.should eq("input_file")
      content["file_url"].as_s.should eq("https://example.com/doc.pdf")
      content["filename"]?.try(&.raw).should be_nil
    end

    it "keeps the default filename for base64 PDF input" do
      doc = Crig::Completion::Document.base64("dGVzdA==", Crig::Completion::DocumentMediaType::PDF)
      content = Crig::Completion::UserContent.new(
        Crig::Completion::UserContent::Kind::Document,
        document: doc,
      )
      items = InputItem.from_completion_message(Crig::Completion::Message.from(content))
      json = items.first.to_json_value
      input_file = json["content"].as_a.first

      input_file["file_data"].as_s.should eq("data:application/pdf;base64,dGVzdA==")
      input_file["filename"].as_s.should eq("document.pdf")
      input_file["file_url"]?.should be_nil
    end

    it "serializes file-ID documents as input-file content" do
      content = Crig::Completion::UserContent.document_file_id("file_abc")
      items = InputItem.from_completion_message(Crig::Completion::Message.from(content))
      json = items.first.to_json_value
      input_file = json["content"].as_a.first

      json["type"].as_s.should eq("message")
      json["role"].as_s.should eq("user")
      input_file["type"].as_s.should eq("input_file")
      input_file["file_id"].as_s.should eq("file_abc")
      input_file["file_data"]?.should be_nil
      input_file["file_url"]?.should be_nil
    end
  end
end
