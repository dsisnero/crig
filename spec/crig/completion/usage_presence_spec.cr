require "../../spec_helper"

describe "Completion::Usage counter presence (v0.43)" do
  it "keeps an absent counter distinct from a reported zero" do
    absent = Crig::Completion::Usage.from_json(%({"input_tokens":10,"output_tokens":5}))
    absent.total_tokens.should be_nil

    zero = Crig::Completion::Usage.from_json(%({"total_tokens":0}))
    zero.total_tokens.should eq(0)
  end

  it "treats an all-absent usage as unreported and any reported counter as reported" do
    Crig::Completion::Usage.new.is_reported?.should be_false
    Crig::Completion::Usage.new(input_tokens: 0).is_reported?.should be_true
    Crig::Completion::Usage.new(output_tokens: 5).is_reported?.should be_true
  end

  it "omits absent counters from serialization but keeps reported zeros" do
    serialized = JSON.parse(Crig::Completion::Usage.new(input_tokens: 10).to_json)
    serialized.as_h.has_key?("input_tokens").should be_true
    serialized.as_h.has_key?("total_tokens").should be_false

    zeroed = JSON.parse(Crig::Completion::Usage.new(input_tokens: 0).to_json)
    zeroed["input_tokens"].as_i.should eq(0)
  end

  it "preserves presence when summing usage counters" do
    absent = Crig::Completion::Usage.new
    some = Crig::Completion::Usage.new(input_tokens: 5, output_tokens: 0)

    (absent + absent).input_tokens.should be_nil
    (absent + some).input_tokens.should eq(5)
    (some + absent).input_tokens.should eq(5)
    (some + some).input_tokens.should eq(10)
    (some + some).output_tokens.should eq(0)
  end

  # The pin derives `Option<u64>`, as the standard library's derive does here:
  # the widest count is one integer token, and a numeric string, a fraction or a
  # negative is not a count.
  it "reads a counter past the signed range exactly and refuses a non-integer token" do
    Crig::Completion::Usage.from_json(%({"input_tokens":18446744073709551615}))
      .input_tokens.should eq(UInt64::MAX)

    [%({"input_tokens":"10"}), %({"input_tokens":10.5}), %({"input_tokens":-1})].each do |json|
      expect_raises(JSON::SerializableError) { Crig::Completion::Usage.from_json(json) }
    end
  end

  it "round-trips an absent counter as absent" do
    usage = Crig::Completion::Usage.new(input_tokens: 10, output_tokens: 5)
    reparsed = Crig::Completion::Usage.from_json(usage.to_json)

    reparsed.input_tokens.should eq(10)
    reparsed.total_tokens.should be_nil
  end

  it "carries absent counters through a completion response" do
    usage = Crig::Completion::Usage.new(input_tokens: 10, output_tokens: 5)
    choice = [Crig::Completion::AssistantContent.text("hi")]
    response = Crig::Completion::CompletionResponse(JSON::Any).new(choice, usage, JSON.parse("{}"))

    response.usage.total_tokens.should be_nil
    response.usage.input_tokens.should eq(10)
    response.metadata.usage.total_tokens.should be_nil
  end

  it "carries absent counters through a streamed terminal" do
    stream = SpecNative.reply(
      [Crig::Completion::AssistantContent.text("done")],
      usage: Crig::Completion::Usage.new(total_tokens: 7),
      provider: "openai",
    )
    while stream.next_item
    end
    response = stream.finish

    response.usage.total_tokens.should eq(7)
    response.usage.input_tokens.should be_nil
  end
end
