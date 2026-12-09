require "../../spec_helper"

# A message's stored full-width offsets crossing an effect door (Phase 6 slice
# 32's deferral, closed here): a memory append's request, a memory load's
# answer, an outcome that carries a completion, and a whole effect record all
# read the history from its own tokens, so a `UInt64` offset past the signed
# range survives instead of narrowing to a `Float64`.
private alias WidthMemoryOp = Crig::Effect::MemoryOp
private alias WidthMemoryOutcome = Crig::Effect::MemoryOutcome
private alias WidthOutcome = Crig::Effect::Outcome
private alias WidthRecord = Crig::Effect::EffectRecord
private alias WidthKind = Crig::Effect::EffectKind
private alias WidthId = Crig::Effect::EffectId
private alias WidthKey = Crig::Effect::HandlerKey
private alias WidthContent = Crig::Completion::UserContent
private alias WidthMessage = Crig::Completion::Message

# A text whose citation source spans the last two `UInt64` values.
private def width_text : Crig::Completion::Text
  range = Crig::Completion::DocumentRange.chars((UInt64::MAX - 1)...UInt64::MAX)
  location = Crig::Completion::SourceLocation.document(3_u32, "document", range)
  source = Crig::Completion::Source.new(location).title("Source")
  text = Crig::Completion::Text.new("answer")
  citation = Crig::Completion::Citation.new([source])
  citation.span = text.span(0...6)
  text.with_citations([citation])
end

private def width_message : WidthMessage
  WidthMessage.user([WidthContent.new(WidthContent::Kind::Text, text: width_text)])
end

private def width_within(text : Crig::Completion::Text?) : Crig::Completion::DocumentRange
  citation = text.try(&.citations.first) || raise "the text carries its citation"
  citation.sources[0].location.within || raise "the source carries its range"
end

private def width_seen(range : Crig::Completion::DocumentRange) : Nil
  range.start.should eq(UInt64::MAX - 1)
  range.end.should eq(UInt64::MAX)
end

private def width_conversation : Crig::ConversationId
  Crig::ConversationId.from("chat-1")
end

describe "full-width history through the effect doors" do
  it "keeps a memory append's offsets through the request door" do
    op = WidthMemoryOp.append(width_conversation, [width_message])

    restored = WidthMemoryOp.from_json(op.to_json)
    restored.append?.should be_true
    restored.conversation.should eq(op.conversation)
    messages = restored.messages.not_nil!
    messages.size.should eq(1)
    part = messages.first.content.first.as(WidthContent)
    width_seen(width_within(part.text))
    restored.to_json.should eq(op.to_json)
  end

  it "keeps a memory load's offsets through the answer door" do
    loaded = WidthMemoryOutcome.loaded([width_message])

    restored = WidthMemoryOutcome.from_json(loaded.to_json)
    restored.kind.loaded?.should be_true
    part = restored.messages.not_nil!.first.content.first.as(WidthContent)
    width_seen(width_within(part.text))
    restored.to_json.should eq(loaded.to_json)
  end

  it "keeps a completion's offsets through the outcome door" do
    content = Crig::Completion::AssistantContent.new(
      Crig::Completion::AssistantContent::Kind::Text,
      text: width_text,
    )
    response = Crig::Completion::CompletionResponse(JSON::Any).new(
      [content],
      Crig::Completion::Usage.new(input_tokens: 3_u64),
      JSON.parse(%({})),
      provider: "provider",
    )
    outcome = WidthOutcome.completion(response)

    restored = WidthOutcome.from_json(outcome.to_json)
    completion = restored.completion.not_nil!
    width_seen(width_within(completion.choice.first.text))
    # The counters keep their unsigned width too.
    completion.usage.input_tokens.should eq(3_u64)
    restored.to_json.should eq(outcome.to_json)
  end

  it "keeps a whole record's offsets, id and parent" do
    op = WidthMemoryOp.load(width_conversation)
    root = WidthRecord.new(
      tool_output: nil,
      id: WidthId.from_raw(UInt64::MAX),
      key: WidthKey.from("memory:load"),
      kind: WidthKind.memory(op),
      outcome: WidthOutcome.memory(WidthMemoryOutcome.loaded([width_message])),
    )
    nested = WidthRecord.new(
      tool_output: nil,
      id: WidthId.from_raw(2_u64),
      key: WidthKey.from("memory:load"),
      kind: WidthKind.memory(op),
      outcome: WidthOutcome.memory(WidthMemoryOutcome.loaded([width_message])),
      parent: root.id,
      scope: "run-1",
    )

    restored = WidthRecord.from_json(nested.to_json)
    restored.id.should eq(nested.id)
    restored.parent.should eq(root.id)
    answer = restored.outcome.as(WidthOutcome).memory.not_nil!
    part = answer.messages.not_nil!.first.content.first.as(WidthContent)
    width_seen(width_within(part.text))
    restored.to_json.should eq(nested.to_json)
  end
end
