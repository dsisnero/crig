require "../spec_helper"

private def transcript_call(id : String) : Crig::Completion::AssistantContent
  Crig::Completion::AssistantContent.tool_call(id, "add", JSON.parse("{}"))
end

private def transcript_result(id : String) : Crig::Completion::UserContent
  Crig::Completion::UserContent.new(
    Crig::Completion::UserContent::Kind::ToolResult,
    tool_result: Crig::Completion::ToolResult.new(Crig::Completion::CallId.from_wire(id), "add", [Crig::Completion::ToolResultContent.text("3")]),
  )
end

private def transcript_assistant(content : Array(Crig::Completion::AssistantContent)) : Crig::Completion::Message
  Crig::Completion::Message.new(
    Crig::Completion::Message::Role::Assistant,
    content.map { |item| item.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent) },
  )
end

private def transcript_user(content : Array(Crig::Completion::UserContent)) : Crig::Completion::Message
  Crig::Completion::Message.new(
    Crig::Completion::Message::Role::User,
    content.map { |item| item.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent) },
  )
end

describe Crig::Transcript do
  it "accepts canonical transcripts" do
    history = [
      Crig::Completion::Message.user("hi"),
      transcript_assistant([transcript_call("c1")]),
      transcript_user([transcript_result("c1")]),
      transcript_assistant([Crig::Completion::AssistantContent.text("done")]),
      Crig::Completion::Message.user("thanks"),
    ]

    Crig::Transcript.validate_canonical(history)
    Crig::Transcript.validate_canonical([] of Crig::Completion::Message)
  end

  it "rejects consecutive assistant messages" do
    error = expect_raises(Crig::Transcript::TranscriptError) do
      Crig::Transcript.validate_canonical([
        transcript_assistant([Crig::Completion::AssistantContent.text("a")]),
        transcript_assistant([Crig::Completion::AssistantContent.text("b")]),
      ])
    end

    error.kind.consecutive_assistant?.should be_true
    error.index.should eq(1)
  end

  it "rejects unanswered and orphan tool results" do
    unanswered = expect_raises(Crig::Transcript::TranscriptError) do
      Crig::Transcript.validate_canonical([
        transcript_assistant([transcript_call("c1")]),
        Crig::Completion::Message.user("no result"),
      ])
    end
    unanswered.kind.unanswered_tool_call?.should be_true

    orphan = expect_raises(Crig::Transcript::TranscriptError) do
      Crig::Transcript.validate_canonical([
        Crig::Completion::Message.user("hi"),
        transcript_user([transcript_result("ghost")]),
      ])
    end
    orphan.kind.orphan_tool_result?.should be_true

    trailing = expect_raises(Crig::Transcript::TranscriptError) do
      Crig::Transcript.validate_canonical([
        transcript_assistant([transcript_call("c1")]),
      ])
    end
    trailing.kind.unanswered_tool_call?.should be_true
  end

  it "matches a result to its own call regardless of order" do
    Crig::Transcript.validate_canonical([
      transcript_assistant([transcript_call("c1"), transcript_call("c2")]),
      transcript_user([transcript_result("c2"), transcript_result("c1")]),
    ])

    error = expect_raises(Crig::Transcript::TranscriptError) do
      Crig::Transcript.validate_canonical([
        transcript_assistant([transcript_call("c1")]),
        transcript_user([transcript_result("c2")]),
      ])
    end
    error.kind.orphan_tool_result?.should be_true
  end

  it "shapes real and synthetic tool results" do
    output = Crig::Transcript.tool_result_output(Crig::Completion::CallId.from_wire("c1"), "add", Crig::Tool::ToolOutput.json(JSON.parse(%({"sum":3}))))
    result = output.tool_result.not_nil!
    result.call.wire.should eq("c1")
    result.name.should eq("add")
    result.content.first.kind.json?.should be_true
    result.content.first.json_value.should eq(JSON.parse(%({"sum":3})))

    verbatim = Crig::Transcript.tool_result_message(Crig::Completion::CallId.from_wire("c2"), "add", %({"sum":3}))
    content = verbatim.tool_result.not_nil!.content.first
    content.kind.text?.should be_true
    content.text.not_nil!.text.should eq(%({"sum":3}))
  end
end
