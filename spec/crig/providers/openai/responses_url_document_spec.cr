require "../../../spec_helper"

module Crig::Providers::OpenAI
  describe "URL documents in the Responses API (upstream #2632)" do
    it "sends a URL document without a named type as an input file" do
      doc = Crig::Completion::UserContent.document_url("https://example.com/report")
      items = InputItem.from_completion_message(Crig::Completion::Message.user(doc))

      items.size.should eq(1)
      content = items.first.to_json_value["content"].as_a.first
      content["type"].as_s.should eq("input_file")
      content["file_url"].as_s.should eq("https://example.com/report")
      content["filename"]?.try(&.raw).should be_nil
      content["file_id"]?.should be_nil
      content["file_data"]?.should be_nil
    end

    it "still refuses a URL with an unrecognized named type" do
      doc = Crig::Completion::UserContent.document_url("https://example.com/file.txt", Crig::Completion::DocumentMediaType::TXT)
      message = Crig::Completion::Message.user(doc)

      expect_raises(Crig::Completion::CompletionError, /Unsupported document type/) do
        InputItem.from_completion_message(message)
      end
    end
  end
end
