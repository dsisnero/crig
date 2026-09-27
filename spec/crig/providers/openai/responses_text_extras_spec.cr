require "../../../spec_helper"

module Crig::Providers::OpenAI
  describe AssistantContent do
    it "retains output-text annotations through core conversion and Responses replay" do
      wire = AssistantContent.from_json_value(JSON.parse(%({
        "type":"output_text", "text":"cited",
        "annotations":[{"type":"url_citation","url":"https://example.com"}]
      })))

      core = wire.to_completion_content
      params = core.text.not_nil!.additional_params.not_nil!
      params["openai_responses"]["annotations"][0]["url"].as_s.should eq("https://example.com")

      message = Crig::Completion::Message.new(
        Crig::Completion::Message::Role::Assistant,
        Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(
          core.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)
        ),
        "msg_123",
      )
      replayed = InputItem.from_completion_message(message).first.to_json_value
      replayed["content"][0]["annotations"][0]["url"].as_s.should eq("https://example.com")
    end

    it "never replays reserved output-text fields from stored extras" do
      core = Crig::Completion::AssistantContent.text(
        "real",
        JSON.parse(%({"openai_responses":{"type":"evil_type","text":"evil","annotations":["kept"]}})),
      )
      message = Crig::Completion::Message.new(
        Crig::Completion::Message::Role::Assistant,
        Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(
          core.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)
        ),
        "msg_123",
      )

      replayed = InputItem.from_completion_message(message).first.to_json_value["content"].as_a.first
      replayed["type"].as_s.should eq("output_text")
      replayed["text"].as_s.should eq("real")
      replayed["annotations"].as_a.map(&.as_s).should eq(["kept"])
    end

    it "only replays empty annotated text when an assistant message id can carry its extras" do
      own_extras = JSON.parse(%({"openai_responses":{"annotations":["kept"]}}))
      foreign_extras = JSON.parse(%({"anthropic_content":{"type":"server_tool_use","id":"srv_1"}}))
      assistant_message = ->(text : String, additional_params : JSON::Any, id : String?) do
        content = Crig::Completion::AssistantContent.text(text, additional_params)
        Crig::Completion::Message.new(
          Crig::Completion::Message::Role::Assistant,
          Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(
            content.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)
          ),
          id,
        )
      end

      foreign = assistant_message.call("", foreign_extras, nil)
      InputItem.from_completion_message(foreign).should be_empty

      own_with_id = assistant_message.call("", own_extras, "msg_1")
      replayed = InputItem.from_completion_message(own_with_id)
      replayed.size.should eq(1)
      replayed.first.to_json_value["content"][0]["annotations"].as_a.map(&.as_s).should eq(["kept"])

      own_without_id = assistant_message.call("", own_extras, nil)
      InputItem.from_completion_message(own_without_id).should be_empty
    end

    it "keeps bare output text free of provider extras" do
      core = AssistantContent.output_text("plain").to_completion_content
      core.text.not_nil!.additional_params.should be_nil
    end
  end
end
