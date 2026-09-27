require "../../../spec_helper"

module Crig::Providers::Anthropic
  describe Content do
    it "preserves text citations through generic assistant content and back to Anthropic" do
      citation = JSON.parse(%({
        "type":"char_location",
        "cited_text":"The grass is green.",
        "document_index":0,
        "start_char_index":0,
        "end_char_index":20
      }))
      wire = Content.from_json_value(JSON.parse(%({
        "type":"text",
        "text":"the grass is green",
        "citations":[#{citation.to_json}]
      })))

      core = wire.to_core_assistant_content
      core.text.not_nil!.additional_params.not_nil!["citations"][0]["cited_text"].as_s.should eq("The grass is green.")

      replayed = Message.from_core_message(Crig::Completion::Message.new(
        Crig::Completion::Message::Role::Assistant,
        Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(
          core.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)
        ),
      ))
      replayed_json = Crig::Providers::OpenAI.build_json_any { |json| replayed.to_json(json) }
      replayed_json["content"][0]["citations"][0]["type"].as_s.should eq("char_location")
    end

    it "omits citation parameters for plain text" do
      core = Content.text("hello").to_core_assistant_content
      core.text.not_nil!.additional_params.should be_nil
    end

    it "rejects malformed payloads for known citation types during request conversion" do
      content = Crig::Completion::AssistantContent.text(
        "bad citation",
        JSON.parse(%({"citations":[{"type":"char_location","cited_text":"bad"}]})),
      )
      message = Crig::Completion::Message.new(
        Crig::Completion::Message::Role::Assistant,
        Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(
          content.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)
        ),
      )

      expect_raises(Crig::Completion::MessageError, "not valid Anthropic citations") do
        Message.from_core_message(message)
      end
    end
  end
end
