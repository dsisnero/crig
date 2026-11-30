require "../../spec_helper"

# A stream transcript restored from what a host persisted (upstream #2419,
# #2617): the item sequence carries the reasoning signatures and tool-call
# signatures a continuation needs, and only a sequence the writer could have
# produced restores as a whole transcript.
private def transcript_round_trip_items : Array(Crig::Streaming::Item(Crig::Streaming::StreamEvent))
  [
    Crig::Streaming::Item(Crig::Streaming::StreamEvent).event(
      Crig::Streaming::StreamEvent.start(Crig::Streaming::Part.new(0), Crig::Streaming::PartKind::Reasoning),
    ),
    Crig::Streaming::Item(Crig::Streaming::StreamEvent).event(
      Crig::Streaming::StreamEvent.reasoning(Crig::Streaming::Part.new(0), "weigh it"),
    ),
    Crig::Streaming::Item(Crig::Streaming::StreamEvent).event(
      Crig::Streaming::StreamEvent.ended(
        Crig::Streaming::Part.new(0),
        Crig::Completion::AssistantContent.new(
          Crig::Completion::AssistantContent::Kind::Reasoning,
          reasoning: Crig::Completion::Reasoning.new(
            [Crig::Completion::ReasoningContent.text("weigh it", "sig-think-1")],
          ),
          reasoning_issuer: Crig::Completion::Issuer.new("anthropic"),
        ),
      ),
    ),
    Crig::Streaming::Item(Crig::Streaming::StreamEvent).event(
      Crig::Streaming::StreamEvent.start(Crig::Streaming::Part.new(1), Crig::Streaming::PartKind::ToolCall, "lookup_order"),
    ),
    Crig::Streaming::Item(Crig::Streaming::StreamEvent).event(
      Crig::Streaming::StreamEvent.arguments(Crig::Streaming::Part.new(1), %({"order_id":"A-1"})),
    ),
    Crig::Streaming::Item(Crig::Streaming::StreamEvent).event(
      Crig::Streaming::StreamEvent.ended(
        Crig::Streaming::Part.new(1),
        Crig::Completion::AssistantContent.new(
          Crig::Completion::AssistantContent::Kind::ToolCall,
          tool_call: Crig::Completion::ToolCall.new(
            "fc_1",
            Crig::Completion::ToolFunction.new("lookup_order", JSON.parse(%({"order_id":"A-1"}))),
            "sig-call-1",
            nil,
            provider: Crig::Completion::ProviderCallId.new("call_1"),
          ),
        ),
      ),
    ),
  ]
end

describe Crig::Streaming::Transcript do
  it "restores the signatures a continuation needs" do
    transcript = Crig::Streaming::Transcript.from_items(transcript_round_trip_items)
    restored = Crig::Streaming::Transcript.parse(JSON.parse(transcript.to_json))

    restored.should eq(transcript)
    restored.to_json.should eq(transcript.to_json)

    ended = restored.items.compact_map(&.event).select(&.event.end?)
    reasoning = ended[0].content.not_nil!
    reasoning.reasoning_issuer.not_nil!.name.should eq("anthropic")
    reasoning.reasoning.not_nil!.first_signature.should eq("sig-think-1")

    call = ended[1].content.not_nil!
    call.tool_call.not_nil!.signature.should eq("sig-call-1")
    call.tool_call.not_nil!.wire_call_id.should eq("call_1")
  end

  it "restores a stopped stream only as a prefix" do
    # A stream that stopped before a part ended: a cancellation or an error.
    items = transcript_round_trip_items[0, 2]
    stopped = Crig::Streaming::Transcript.from_items(items)
    stored = JSON.parse(stopped.to_json)

    expect_raises(Crig::Streaming::SequenceError) do
      Crig::Streaming::Transcript.parse(stored)
    end

    restored = Crig::Streaming::Transcript.parse_prefix(stored)
    restored.should eq(stopped)
    restored.size.should eq(2)
  end
end
