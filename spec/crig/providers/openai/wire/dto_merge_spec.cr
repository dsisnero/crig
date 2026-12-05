require "../../../../spec_helper"

# Upstream `providers/openai/wire/dto/tests.rs`: the fragment merge, one rule at
# a time. The terminal document and the streamed decoder share
# `Fragments.merge`, so these rules pin both.
private alias Fragments = Crig::Providers::OpenAI::Wire::Chat::Fragments

private def dto_merged(target : String, deltas : Array(String)) : JSON::Any
  object = JSON.parse(target).as_h? || raise "the target is an object"
  deltas.each do |delta|
    fields = JSON.parse(delta).as_h? || raise "a delta is an object"
    Fragments.merge(object, fields)
  end
  JSON::Any.new(object)
end

describe "the Chat fragment merge (dto::merge_fields)" do
  it "appends fragment strings and restates identifiers" do
    call = dto_merged(%({}), [
      %({"id": "call_1", "arguments": "{\\"a\\""}),
      %({"id": "call_1", "arguments": ":1}"}),
    ])
    call.should eq(JSON.parse(%({"id": "call_1", "arguments": "{\\"a\\":1}"})))
  end

  it "lets a null argument placeholder give way to the first real fragment" do
    call = dto_merged(%({"arguments": "null"}), [%({"arguments": " "}), %({"arguments": "{}"})])
    # Blank text does not displace the placeholder; the first real fragment does.
    call.should eq(JSON.parse(%({"arguments": "{}"})))
  end

  it "never erases a value with null and an empty string" do
    item = dto_merged(%({"id": "call_1", "name": "lookup"}), [%({"id": "", "name": null})])
    item.should eq(JSON.parse(%({"id": "call_1", "name": "lookup"})))
  end

  it "replaces a non-fragment string with a later one" do
    dto_merged(%({"type": "function"}), [%({"type": "custom"})])
      .should eq(JSON.parse(%({"type": "custom"})))
  end

  it "extends arrays and merges objects key by key" do
    item = dto_merged(
      %({"annotations": [1], "function": {"name": "f", "arguments": "{"}}),
      [%({"annotations": [2], "function": {"arguments": "}"}})])

    item.should eq(JSON.parse(
      %({"annotations": [1, 2], "function": {"name": "f", "arguments": "{}"}})))
  end

  it "never replaces a value with one of another type, but fills a null" do
    item = dto_merged(
      %({"index": 0, "extra": null}),
      [%({"index": "zero", "extra": {"k": 1}})])

    item.should eq(JSON.parse(%({"index": 0, "extra": {"k": 1}})))
  end

  it "turns content into parts once either side is a part array" do
    message = dto_merged(%({"content": "Hel"}), [
      %({"content": [{"type": "text", "text": "lo"}]}),
      %({"content": [{"type": "image_url", "image_url": {"url": "u"}}]}),
      %({"content": "!"}),
    ])

    message.should eq(JSON.parse(%({"content": [
      {"type": "text", "text": "Hello"},
      {"type": "image_url", "image_url": {"url": "u"}},
      {"type": "text", "text": "!"}
    ]})))
  end

  it "adds no part for empty or non-text content" do
    message = dto_merged(%({"content": ""}), [
      %({"content": [{"type": "text", "text": "a"}]}),
      %({"content": [7]}),
    ])
    # A part that is not an object is kept as it came, after the text.
    message.should eq(JSON.parse(%({"content": [{"type": "text", "text": "a"}, 7]})))

    dto_merged(%({"content": 3}), [%({"content": []})])
      .should eq(JSON.parse(%({"content": []})))
  end

  it "continues the last thinking part" do
    message = dto_merged(
      %({"content": [{"type": "thinking", "thinking": [{"type": "text", "text": "a"}]}]}),
      [%({"content": [
        {"type": "thinking", "thinking": [{"type": "text", "text": "b"}], "signature": "s"},
        {"type": "untyped"},
        {"no": "type"}
      ]})])

    message.should eq(JSON.parse(%({"content": [
      {"type": "thinking", "thinking": [{"type": "text", "text": "ab"}], "signature": "s"},
      {"type": "untyped"},
      {"no": "type"}
    ]})))
  end

  it "inserts a new key" do
    target = {} of String => JSON::Any
    Fragments.merge(target, {"refusal" => JSON::Any.new(nil)})
    JSON::Any.new(target).should eq(JSON.parse(%({"refusal": null})))
  end
end

# Upstream `internal/openai_chat_completions_compatible/tests.rs`: a dialect
# states its own finish vocabulary on top of the shared one, and every dialect
# shares the stop spellings compatible servers use.
private alias CompatibleFinishes = Crig::Providers::Internal::OpenAICompatible

describe "the shared Chat finish vocabulary" do
  it "lets a dialect state its own vocabulary on top of the shared one" do
    zai = Crig::Providers::OpenAI::Wire::Dialects::ZAI.quirks.chat
    openai = Crig::Providers::OpenAI::Wire::Dialects::OPENAI.quirks.chat

    # Z.AI's context-window stop is a length stop there and unknown elsewhere.
    CompatibleFinishes.finish_reason("model_context_window_exceeded", zai)
      .kind.length?.should be_true
    CompatibleFinishes.finish_reason("sensitive", zai)
      .kind.content_filter?.should be_true
    unknown = CompatibleFinishes.finish_reason("model_context_window_exceeded", openai)
    unknown.kind.other?.should be_true
    unknown.other.should eq("model_context_window_exceeded")
  end

  it "shares the stop spellings compatible servers use" do
    dialects = [
      Crig::Providers::OpenAI::Wire::Dialects::OPENAI,
      Crig::Providers::OpenAI::Wire::Dialects::TOGETHER,
      Crig::Providers::OpenAI::Wire::Dialects::ZAI,
    ]
    %w[stop end eos end_turn stop_sequence].each do |reason|
      dialects.each do |dialect|
        CompatibleFinishes.finish_reason(reason, dialect.quirks.chat).kind.stop?.should be_true
      end
    end

    malformed = CompatibleFinishes.finish_reason(
      "MALFORMED", Crig::Providers::OpenAI::Wire::Dialects::OPENAI.quirks.chat)
    malformed.kind.other?.should be_true
    malformed.other.should eq("MALFORMED")
  end
end
