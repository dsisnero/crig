require "../../../spec_helper"

# Characterization of the boundary-less reasoning accumulator (upstream
# `providers/internal/thoughts.rs`, #2538): fragments extend one part until
# output interleaves, and the wire's signature closes the part it signs or
# stands as a replayable part of its own.
private alias ThoughtsShared = Crig::Wire::Shared(
  Crig::Operation::Completion,
  Crig::Streaming::StreamEvent,
  Crig::Operation::Finish,
  Crig::Operation::Turn,
)

private alias ThoughtsWriter = Crig::Wire::Out(
  Crig::Operation::Completion,
  Crig::Streaming::StreamEvent,
  Crig::Operation::Finish,
  Crig::Operation::Turn,
)

private def thoughts_shared : ThoughtsShared
  ThoughtsShared.new(Crig::Operation::Turn.new("openai"))
end

private def thoughts_writer(shared : ThoughtsShared) : ThoughtsWriter
  ThoughtsWriter.new(shared)
end

private def thoughts_absorbed(shared : ThoughtsShared) : Crig::Operation::Turn
  turn = shared.fold
  while item = shared.items.shift?
    turn.absorb(item.event.not_nil!)
  end
  turn
end

private def reasoning_texts(turn : Crig::Operation::Turn) : Array(String)
  turn.snapshot.compact_map do |part|
    part.reasoning.try { |reasoning| reasoning.content.compact_map(&.text).join }
  end
end

private def reasoning_signatures(turn : Crig::Operation::Turn) : Array(String)
  turn.snapshot.compact_map do |part|
    part.reasoning.try { |reasoning| reasoning.content.first?.try(&.signature) }
  end
end

describe Crig::Providers::Internal::Thoughts do
  it "extends one part with each fragment" do
    shared = thoughts_shared
    writer = thoughts_writer(shared)
    thoughts = Crig::Providers::Internal::Thoughts.new

    thoughts.fragment(writer, "think")
    thoughts.fragment(writer, "ing")
    thoughts.open?.should be_true
    thoughts.close(writer, nil)
    thoughts.open?.should be_false

    reasoning_texts(thoughts_absorbed(shared)).should eq(["thinking"])
  end

  it "closes the part and starts another when output interleaved" do
    shared = thoughts_shared
    writer = thoughts_writer(shared)
    thoughts = Crig::Providers::Internal::Thoughts.new

    thoughts.fragment(writer, "first")
    thoughts.boundary
    thoughts.fragment(writer, "second")
    thoughts.close(writer, nil)

    reasoning_texts(thoughts_absorbed(shared)).should eq(["first", "second"])
  end

  it "closes the signed part with the wire's signature" do
    shared = thoughts_shared
    writer = thoughts_writer(shared)
    thoughts = Crig::Providers::Internal::Thoughts.new

    thoughts.fragment(writer, "thinking")
    thoughts.signature(writer, "sig-1")

    absorbed = thoughts_absorbed(shared)
    reasoning_texts(absorbed).should eq(["thinking"])
    reasoning_signatures(absorbed).should eq(["sig-1"])
  end

  it "writes a signature-only part when nothing unsigned is left" do
    shared = thoughts_shared
    writer = thoughts_writer(shared)
    thoughts = Crig::Providers::Internal::Thoughts.new

    thoughts.signature(writer, "sig-2")
    thoughts.signed?.should be_true

    absorbed = thoughts_absorbed(shared)
    reasoning_texts(absorbed).should eq([""])
    reasoning_signatures(absorbed).should eq(["sig-2"])
  end
end
