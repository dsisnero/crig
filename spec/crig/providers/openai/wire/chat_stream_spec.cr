require "../../../../spec_helper"

# The Chat Completions stream's hard cases (ported from
# `providers/openai/wire/chat/hard_case_tests.rs`, upstream #2538, #2617):
# each reply the shared pending-call buffer must assemble — ids and names
# that arrive late or never, a reused index, interleaved indices, whole calls
# in one chunk, `null` placeholders, a length cut inside a call, and a
# provider id sent twice.
describe Crig::Providers::OpenAI::Wire::Chat::StreamDecoder do
  it "opens a call whose id and name arrive late" do
    stream = chat_stream([
      chat_call(0, nil, nil, %({"a":)),
      chat_call(0, nil, "add", "1,"),
      chat_call(0, "call_late", nil, %("b":2})),
      chat_finish("tool_calls"),
      CHAT_DONE,
    ])
    while stream.next_item
    end

    calls = chat_calls(stream.finish)
    calls.size.should eq(1)
    calls[0].id.wire.should eq("call_late")
    calls[0].function.name.should eq("add")
    calls[0].function.arguments.should eq(JSON.parse(%({"a":1,"b":2})))
  end

  it "issues a distinct id for each call the provider sent without one" do
    stream = chat_stream([
      chat_call(0, nil, "add", %({"a":1})),
      chat_call(1, nil, "add", %({"a":2})),
      chat_finish("tool_calls"),
      CHAT_DONE,
    ])
    while stream.next_item
    end

    calls = chat_calls(stream.finish)
    calls.size.should eq(2)
    calls[0].id.local?.should be_true
    calls[1].id.local?.should be_true
    calls[0].id.should_not eq(calls[1].id)
    calls[0].function.arguments.should eq(JSON.parse(%({"a":1})))
    calls[1].function.arguments.should eq(JSON.parse(%({"a":2})))
  end

  it "delivers the call a reused index held" do
    stream = chat_stream([
      chat_call(0, "call_1", "add", %({"a":1})),
      chat_call(0, "call_2", "subtract", %({"a":2})),
      chat_finish("tool_calls"),
      CHAT_DONE,
    ])
    while stream.next_item
    end

    chat_call_ids(stream.finish).should eq(["call_1", "call_2"])
  end

  it "assembles the arguments of interleaved indices" do
    stream = chat_stream([
      chat_call(0, "call_a", "add", %({"a":)),
      chat_call(1, "call_b", "add", %({"a":)),
      chat_call(0, nil, nil, "1}"),
      chat_call(1, nil, nil, "2}"),
      chat_finish("tool_calls"),
      CHAT_DONE,
    ])
    while stream.next_item
    end

    assembled = chat_calls(stream.finish).map do |call|
      {call.id.wire, call.function.arguments}
    end
    assembled.should eq([
      {"call_a", JSON.parse(%({"a":1}))},
      {"call_b", JSON.parse(%({"a":2}))},
    ])
  end

  it "folds a whole call sent in one chunk on llama.cpp" do
    stream = chat_stream(
      [
        chat_call(0, "call_whole", "add", %({"a":1,"b":2})),
        chat_finish("tool_calls"),
        CHAT_DONE,
      ],
      quirks: Crig::Providers::OpenAI::Wire::Chat::Quirks.llamacpp,
      name: "llamacpp",
    )
    while stream.next_item
    end

    calls = chat_calls(stream.finish)
    calls.size.should eq(1)
    calls[0].id.wire.should eq("call_whole")
    calls[0].function.arguments.should eq(JSON.parse(%({"a":1,"b":2})))
  end

  it "treats null placeholders as no fragment" do
    stream = chat_stream([
      chat_chunk(%({"content":null,"tool_calls":null})),
      chat_call(0, "call_1", "add", nil),
      chat_call(0, nil, nil, nil),
      chat_call(0, nil, nil, %({"a":1})),
      chat_finish("tool_calls"),
      CHAT_DONE,
    ])
    while stream.next_item
    end

    response = stream.finish
    response.choice.size.should eq(1)
    calls = chat_calls(response)
    calls.size.should eq(1)
    calls[0].function.arguments.should eq(JSON.parse(%({"a":1})))
  end

  it "keeps a length-cut call canonical and a completed call native" do
    stream = chat_stream([
      chat_text("noting"),
      chat_call(0, "call_whole", "record", %({"note":"first"})),
      chat_call(1, "call_cut", "record", %({"note":"The)),
      chat_finish("length"),
      CHAT_DONE,
    ])
    while stream.next_item
    end

    response = stream.finish
    chat_call_ids(response).should eq(["call_whole", "call_cut"])
    chat_calls(response)[1].function.invalid_arguments.should eq(%({"note":"The))
    response.choice.select(&.kind.tool_call?).map(&.native_item.nil?).should eq([false, true])
    response.choice.any? { |part| part.kind.text? && part.text.try(&.text) == "noting" }.should be_true
    response.finish_reason.try(&.kind.length?).should be_true
  end

  it "renames a provider id the reply already used without dropping either call" do
    stream = chat_stream([
      chat_call(0, "call_same", "add", %({"a":1})),
      chat_call(1, "call_same", "add", %({"a":2})),
      chat_finish("tool_calls"), CHAT_DONE,
    ])
    response = stream.finish
    calls = chat_calls(response)
    calls.size.should eq(2)
    calls[0].id.wire.should eq("call_same")
    calls[0].id.local?.should be_false
    calls[1].id.local?.should be_true
    calls[1].id.should_not eq(calls[0].id)
    calls.map(&.function.arguments).should eq([JSON.parse(%({"a":1})), JSON.parse(%({"a":2}))])
    response.choice[1].native_item.should be_nil
  end

  it "starts a named call before its id arrives and keeps text in arrival order" do
    stream = chat_stream([
      chat_text("first "),
      chat_call(0, nil, "add", %({"a":1})),
      chat_text("second"),
      chat_call(0, "call_1", nil, nil),
      chat_finish("tool_calls"),
      CHAT_DONE,
    ])

    events = [] of Crig::Streaming::StreamEvent
    while item = stream.next_item
      if incoming = item.event
        events << incoming
      end
    end
    stream.finish

    call_start = events.index do |event|
      event.event.start? && event.part_kind.try(&.tool_call?)
    end
    call_start.should_not be_nil
    texts = events.each_with_index.compact_map do |event, at|
      {at, event.text} if event.event.text?
    end.to_a
    texts.map { |(_, fragment)| fragment }.should eq(["first ", "second"])
    texts[0][0].should be < call_start.as(Int32)
    texts[1][0].should be > call_start.as(Int32)
  end

  it "consults a gateway's native finish reason when the normalized one is absent" do
    stream = chat_stream(
      [
        chat_call(0, "call_1", "add", %({"a":1})),
        chat_chunk("{}", nil, native_finish: "tool_use"),
        CHAT_DONE,
      ],
      quirks: Crig::Providers::OpenAI::Wire::Chat::Quirks.openrouter,
      name: "openrouter",
    )
    while stream.next_item
    end

    response = stream.finish
    response.finish_reason.try(&.kind.tool_calls?).should be_true
    chat_call_ids(response).should eq(["call_1"])
  end
end

describe "Crig::Providers::OpenAI::Wire::Chat::StreamDecoder reasoning details" do
  it "signs the reasoning text a late signature arrives for" do
    stream = chat_stream(
      [
        chat_chunk(%({"reasoning":"thinking"})),
        chat_text("answer"),
        chat_signature("sig-late"),
        chat_finish("stop"),
        CHAT_DONE,
      ],
      quirks: Crig::Providers::OpenAI::Wire::Chat::Quirks.openrouter,
      name: "openrouter",
    )
    while stream.next_item
    end

    response = stream.finish
    reasoning = chat_reasoning(response)
    reasoning.size.should eq(1)
    reasoning[0].text.should eq("thinking")
    reasoning[0].native.try(&.item["reasoning_details"]).should eq(JSON.parse(%({"details":[{"type":"reasoning.text","text":"","signature":"sig-late","index":0}]}))["details"])
    response.choice.any? { |part| part.kind.text? && part.text.try(&.text) == "answer" }.should be_true
  end

  it "keeps the first signature when a detail is signed twice" do
    stream = chat_stream(
      [
        chat_chunk(%({"reasoning":"thinking"})),
        chat_signature("sig-1"),
        chat_signature("sig-2"),
        chat_text("answer"),
        chat_finish("stop"),
        CHAT_DONE,
      ],
      quirks: Crig::Providers::OpenAI::Wire::Chat::Quirks.openrouter,
      name: "openrouter",
    )
    while stream.next_item
    end

    reasoning = chat_reasoning(stream.finish)
    reasoning.size.should eq(1)
    reasoning[0].text.should eq("thinking")
    reasoning[0].native.try(&.item["reasoning_details"]).should eq(JSON.parse(%({"details":[{"type":"reasoning.text","text":"","signature":"sig-1","index":0}]}))["details"])
  end

  it "writes a whole encrypted reasoning block before the text" do
    stream = chat_stream(
      [
        chat_encrypted_reasoning("cipher-blob"),
        chat_text("answer"),
        chat_finish("stop"),
        CHAT_DONE,
      ],
      quirks: Crig::Providers::OpenAI::Wire::Chat::Quirks.openrouter,
      name: "openrouter",
    )
    while stream.next_item
    end

    response = stream.finish
    blocks = chat_reasoning(response)
    blocks.size.should eq(1)
    blocks[0].text.should eq("")
    blocks[0].native.try(&.item["reasoning_details"]).should eq(JSON.parse(%({"details":[{"type":"reasoning.encrypted","data":"cipher-blob","index":0}]}))["details"])
    # The turn's own reasoning is written before the text it accompanies.
    response.choice.first.kind.reasoning?.should be_true
    response.choice.any? { |part| part.kind.text? && part.text.try(&.text) == "answer" }.should be_true
  end
end
