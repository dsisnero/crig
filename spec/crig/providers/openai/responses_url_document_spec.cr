require "../../../spec_helper"

module Crig::Providers::OpenAI
  describe "URL documents in the Responses API (upstream #2632)" do
    it "sends a URL document without a named type as an input file" do
      doc = Crig::Completion::UserContent.document_url("https://example.com/report")
      items = responses_input_items([Crig::Completion::Message.user(doc)])
      items.size.should eq(1)
      content = items.first["content"].as_a.first
      content["type"].as_s.should eq("input_file")
      content["file_url"].as_s.should eq("https://example.com/report")
      content["filename"]?.try(&.raw).should be_nil
      content["file_id"]?.should be_nil
      content["file_data"]?.should be_nil
    end

    it "sends a URL document's own media type as an input file" do
      doc = Crig::Completion::UserContent.document_url("https://example.com/file.txt", Crig::Completion::DocumentMediaType::TXT)
      message = Crig::Completion::Message.user(doc)

      content = responses_input_items([message]).first["content"].as_a.first
      content["type"].as_s.should eq("input_file")
      content["file_url"].as_s.should eq("https://example.com/file.txt")
    end
  end
end
