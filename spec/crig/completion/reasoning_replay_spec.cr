require "../../spec_helper"

# Ported from `operation/completion/tests.rs`'s `Turn` reasoning cells and
# `completion/message.rs` (`Message::replays_to`,
# `CompletionRequest::replayable_to`, upstream #2578/#2580): a service
# replaying the reasoning its issuers issued reads only what it may open, so a
# turn holding only foreign reasoning is left out, and reasoning persisted
# without a sealed issuer does not replay.
private def reasoning_content(issuer : String?, text : String = "thinking") : Crig::Completion::AssistantContent
  Crig::Completion::AssistantContent.new(
    Crig::Completion::AssistantContent::Kind::Reasoning,
    reasoning: Crig::Completion::Reasoning.new([Crig::Completion::ReasoningContent.text(text)]),
    reasoning_issuer: issuer.try { |name| Crig::Completion::Issuer.new(name) },
  )
end

private def assistant_message(*parts : Crig::Completion::AssistantContent) : Crig::Completion::Message
  Crig::Completion::Message.new(
    Crig::Completion::Message::Role::Assistant,
    parts.map(&.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)).to_a,
  )
end

private def anthropic_only : Array(Crig::Completion::Issuer)
  [Crig::Completion::Issuer.new("anthropic")]
end

describe "Reasoning replay scope (v0.43)" do
  describe Crig::Completion::Message do
    it "keeps user and system messages" do
      Crig::Completion::Message.user("hi").replays_to(anthropic_only).should be_true
      Crig::Completion::Message.system("be brief").replays_to(anthropic_only).should be_true
    end

    it "keeps an assistant message with any part other than reasoning" do
      message = assistant_message(
        Crig::Completion::AssistantContent.text("sure"),
        reasoning_content("openai"),
      )
      message.replays_to(anthropic_only).should be_true
    end

    it "keeps an assistant message whose reasoning the replayer issued" do
      assistant_message(reasoning_content("anthropic")).replays_to(anthropic_only).should be_true
    end

    it "drops an assistant message whose every part is foreign reasoning" do
      assistant_message(reasoning_content("openai")).replays_to(anthropic_only).should be_false
      assistant_message(reasoning_content(nil)).replays_to(anthropic_only).should be_false
    end
  end

  describe Crig::Completion::Request::CompletionRequest do
    it "leaves out a turn holding only foreign reasoning" do
      request = Crig::Completion::Request::CompletionRequest.new(
        chat_history: [
          Crig::Completion::Message.user("hi"),
          assistant_message(reasoning_content("openai")),
          assistant_message(reasoning_content("anthropic")),
          Crig::Completion::Message.user("again"),
        ],
      )

      replayable = request.replayable_to(anthropic_only)
      replayable.chat_history.size.should eq(3)
      replayable.chat_history.should_not contain(assistant_message(reasoning_content("openai")))
    end

    it "raises a request error when nothing is left to send" do
      request = Crig::Completion::Request::CompletionRequest.new(
        chat_history: [assistant_message(reasoning_content("openai"))],
      )

      error = expect_raises(Crig::Completion::CompletionError) do
        request.replayable_to(anthropic_only)
      end
      error.kind.request_error?.should be_true
    end
  end

  describe Crig::Completion::AssistantContent do
    it "round-trips a sealed issuer" do
      content = reasoning_content("anthropic", "thought")
      loaded = Crig::Completion::AssistantContent.from_json(content.to_json)

      loaded.reasoning_issuer.not_nil!.name.should eq("anthropic")
      loaded.reasoning.not_nil!.content.size.should eq(1)
    end

    it "loads reasoning persisted before it was sealed without an issuer" do
      content = reasoning_content("anthropic", "old")
      object = JSON.parse(content.to_json).as_h
      object.delete("issuer")

      loaded = Crig::Completion::AssistantContent.from_json(object.to_json)
      loaded.reasoning_issuer.should be_nil
      loaded.reasoning.not_nil!.content.size.should eq(1)
    end
  end
end
