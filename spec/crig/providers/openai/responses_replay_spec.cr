require "../../../spec_helper"

module Crig::Providers::OpenAI
  describe InputItem do
    it "keeps text when id-less reasoning precedes an identified assistant response" do
      assistant = Crig::Completion::Message.new(
        Crig::Completion::Message::Role::Assistant,
        Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).many([
          Crig::Completion::AssistantContent.reasoning("provider reasoning").as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
          Crig::Completion::AssistantContent.text("final answer").as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
        ]),
        "msg_123",
      )

      json = InputItem.from_completion_message(assistant).first.to_json_value
      json["content"].as_a.first["text"].as_s.should eq("final answer")
    end

    it "replays identified assistant text as output text" do
      assistant = Crig::Completion::Message.new(
        Crig::Completion::Message::Role::Assistant,
        Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(
          Crig::Completion::AssistantContent.text("final answer").as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)
        ),
        "msg_123",
      )

      json = InputItem.from_completion_message(assistant).first.to_json_value
      json["content"].as_a.first["type"].as_s.should eq("output_text")
      json["content"].as_a.first["text"].as_s.should eq("final answer")
    end

    it "degrades id-less assistant text to a simple assistant input message" do
      assistant = Crig::Completion::Message.new(
        Crig::Completion::Message::Role::Assistant,
        Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(
          Crig::Completion::AssistantContent.text("final answer").as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)
        ),
      )

      items = InputItem.from_completion_message(assistant)

      items.size.should eq(1)
      json = items.first.to_json_value
      json["type"].as_s.should eq("message")
      json["role"].as_s.should eq("assistant")
      json["content"].as_s.should eq("final answer")
      json.as_h.has_key?("id").should be_false
      json.as_h.has_key?("status").should be_false
    end

    it "skips id-less reasoning without creating an empty input item" do
      assistant = Crig::Completion::Message.new(
        Crig::Completion::Message::Role::Assistant,
        Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(
          Crig::Completion::AssistantContent.reasoning("provider reasoning").as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)
        ),
      )

      InputItem.from_completion_message(assistant).should be_empty
    end

    it "converts structured reasoning with an ID to a reasoning input item" do
      assistant = Crig::Completion::Message.new(
        Crig::Completion::Message::Role::Assistant,
        Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(
          Crig::Completion::AssistantContent.new(
            Crig::Completion::AssistantContent::Kind::Reasoning,
            reasoning: Crig::Completion::Reasoning.new(
              [Crig::Completion::ReasoningContent.summary("structured summary")],
              "rs_123",
            ),
          ).as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)
        ),
        "msg_123",
      )

      items = InputItem.from_completion_message(assistant)

      items.size.should eq(1)
      json = items.first.to_json_value
      json["type"].as_s.should eq("reasoning")
      json["id"].as_s.should eq("rs_123")
      json.as_h.has_key?("role").should be_false
    end

    it "replays reasoning, text, and function calls in assistant-content order" do
      assistant = Crig::Completion::Message.new(
        Crig::Completion::Message::Role::Assistant,
        Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).many([
          Crig::Completion::AssistantContent.new(
            Crig::Completion::AssistantContent::Kind::Reasoning,
            reasoning: Crig::Completion::Reasoning.new(
              [Crig::Completion::ReasoningContent.summary("structured summary")],
              "rs_123",
            ),
          ).as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
          Crig::Completion::AssistantContent.text("final answer").as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
          Crig::Completion::AssistantContent.tool_call_with_call_id(
            "fc_123", "call_123", "lookup", JSON.parse(%({"query":"rig"}))
          ).as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
        ]),
        "msg_123",
      )

      items = InputItem.from_completion_message(assistant)
      items.map(&.to_json_value).map { |item| item["type"].as_s }.should eq(["reasoning", "message", "function_call"])
      items[0].to_json_value["id"].as_s.should eq("rs_123")
      items[1].to_json_value["id"].as_s.should eq("msg_123")
      items[1].to_json_value["content"].as_a.first["text"].as_s.should eq("final answer")
      items[2].to_json_value["call_id"].as_s.should eq("call_123")
    end

    it "preserves text, image, and JSON tool-result boundaries in rich output" do
      tool_result = Crig::Completion::ToolResult.new(
        "result_123",
        "tool",
        [
          Crig::Completion::ToolResultContent.text("before"),
          Crig::Completion::ToolResultContent.image_base64("aW1hZ2U=", Crig::Completion::ImageMediaType::PNG),
          Crig::Completion::ToolResultContent.json(JSON.parse(%({"after":true}))),
        ],
        Crig::Completion::ProviderCallId.new("call_123"),
      )
      message = Crig::Completion::Message.new(
        Crig::Completion::Message::Role::User,
        Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(
          Crig::Completion::UserContent.new(
            Crig::Completion::UserContent::Kind::ToolResult,
            tool_result: tool_result,
          ).as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)
        ),
      )

      output = InputItem.from_completion_message(message).first.to_json_value["output"].as_a
      output.map { |part| part["type"].as_s }.should eq(["input_text", "input_image", "input_text"])
      output[0]["text"].as_s.should eq("before")
      output[1]["image_url"].as_s.should eq("data:image/png;base64,aW1hZ2U=")
      output[2]["text"].as_s.should eq(%({"after":true}))
    end

    it "preserves mixed user and tool-result order" do
      content = [
        Crig::Completion::UserContent.text("before"),
        Crig::Completion::UserContent.tool_result_with_call_id("result-id", "call-id", "tool output"),
        Crig::Completion::UserContent.text("after"),
      ] of (Crig::Completion::UserContent | Crig::Completion::AssistantContent)
      message = Crig::Completion::Message.new(
        Crig::Completion::Message::Role::User,
        Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).many(content),
      )

      items = InputItem.from_completion_message(message).map(&.to_json_value)

      items.map { |item| item["type"].as_s }.should eq(["message", "function_call_output", "message"])
      items[0]["content"].as_a.first["text"].as_s.should eq("before")
      items[1]["call_id"].as_s.should eq("call-id")
      items[2]["content"].as_a.first["text"].as_s.should eq("after")
    end
  end
end
