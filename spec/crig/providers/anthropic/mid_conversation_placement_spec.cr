require "../../../spec_helper"

module Crig::Providers::Anthropic
  describe "mid-conversation system message placement (upstream #2632)" do
    instruction = "From now on, require explicit type annotations."

    it "moves a misplaced system message after the next user turn" do
      history = [
        Crig::Completion::Message.user("Review this code."),
        Crig::Completion::Message.system(instruction),
        Crig::Completion::Message.user("Now review this other file."),
      ]

      system_texts, chat = Wire::MessagesHistory.split(history, true)

      system_texts.should be_empty
      chat.size.should eq(3)
      chat[0].role.user?.should be_true
      chat[1].role.user?.should be_true
      chat[2].role.system?.should be_true
      chat[2].rag_text.should eq(instruction)
    end

    it "defers a system message past tool results" do
      tool_call = Crig::Completion::Message.new(
        Crig::Completion::Message::Role::Assistant,
        Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(
          Crig::Completion::AssistantContent.tool_call_with_call_id(
            "toolu_1", "toolu_1", "lookup", JSON.parse(%({}))
          ).as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)
        ),
      )
      history = [
        Crig::Completion::Message.user("Look it up."),
        tool_call,
        Crig::Completion::Message.system("Answer in Spanish."),
        Crig::Completion::Message.tool_result_with_call_id("toolu_1", "toolu_1", "ok"),
      ]

      system_texts, chat = Wire::MessagesHistory.split(history, true)

      system_texts.should be_empty
      chat.size.should eq(4)
      chat.map(&.role).map(&.to_s).should eq(["User", "Assistant", "User", "System"])
      chat[3].rag_text.should eq("Answer in Spanish.")
    end

    it "hoists a trailing system message no user turn follows" do
      history = [
        Crig::Completion::Message.user("Look it up."),
        Crig::Completion::Message.assistant("Done."),
        Crig::Completion::Message.system("Answer in Spanish."),
      ]

      system_texts, chat = Wire::MessagesHistory.split(history, true)

      system_texts.map { |item| item["text"].as_s }.should eq(["Answer in Spanish."])
      chat.map(&.role).map(&.to_s).should eq(["User", "Assistant"])
    end

    it "keeps a system message before an assistant turn in place" do
      history = [
        Crig::Completion::Message.user("Review this code."),
        Crig::Completion::Message.system(instruction),
        Crig::Completion::Message.assistant("I will."),
      ]

      system_texts, chat = Wire::MessagesHistory.split(history, true)

      system_texts.should be_empty
      chat.map(&.role).map(&.to_s).should eq(["User", "System", "Assistant"])
    end

    it "hoists a leading system message to the top-level system" do
      history = [
        Crig::Completion::Message.system("Global history instruction."),
        Crig::Completion::Message.user("Review this code."),
        Crig::Completion::Message.system(instruction),
      ]

      system_texts, chat = Wire::MessagesHistory.split(history, true)

      system_texts.map { |item| item["text"].as_s }.should eq(["Global history instruction."])
      chat.map(&.role).map(&.to_s).should eq(["User", "System"])
    end

    it "hoists a mid-conversation system message on models that do not keep them" do
      takes_mid_conversation_system?("claude-opus-4-7").should be_false

      history = [
        Crig::Completion::Message.user("Review this code."),
        Crig::Completion::Message.system(instruction),
      ]

      system_texts, chat = Wire::MessagesHistory.split(history, false)

      system_texts.map { |item| item["text"].as_s }.should eq([instruction])
      chat.map(&.role).map(&.to_s).should eq(["User"])
    end
  end
end
