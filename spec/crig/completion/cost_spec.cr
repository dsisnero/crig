require "../../spec_helper"

# `Completion::Cost` — what one or more turns cost in USD (upstream
# `completion::request`'s `Cost`, v0.44.0). A part is `nil` when its source does
# not give it: a provider that reports only a total leaves every part `nil`, and
# one that reports input and output leaves the cache parts `nil`. A part is never
# filled with a placeholder zero, a `nil` part is left out when serialized, and
# an absent one reads back as `nil`. Summing keeps a part only when every side
# has it; the total always sums.
describe Crig::Completion::Cost do
  it "totals the parts it is built from" do
    cost = Crig::Completion::Cost.from_parts(input: 1.0, output: 2.0, cache_read: 0.25, cache_write: 0.5)

    cost.total.should eq(3.75)
    {cost.input, cost.output, cost.cache_read, cost.cache_write}
      .should eq({1.0, 2.0, 0.25, 0.5})
  end

  it "knows no part when it is built from its total" do
    cost = Crig::Completion::Cost.from_total(1.5)

    cost.total.should eq(1.5)
    {cost.input, cost.output, cost.cache_read, cost.cache_write}
      .should eq({nil, nil, nil, nil})
  end

  it "leaves the total alone when a part is set or cleared" do
    cost = Crig::Completion::Cost.from_total(1.0)
      .input(0.25)
      .output(0.5)
      .cache_read(0.125)
      .cache_write(0.0625)

    cost.total.should eq(1.0)
    {cost.input, cost.output, cost.cache_read, cost.cache_write}
      .should eq({0.25, 0.5, 0.125, 0.0625})
    cost.input(nil).input.should be_nil
  end

  it "sums a known part with an unknown one to unknown, and the total always" do
    split = Crig::Completion::Cost.from_parts(input: 1.0, output: 2.0, cache_read: 0.25, cache_write: 0.5)
    (split + split).should eq(Crig::Completion::Cost.from_parts(input: 2.0, output: 4.0, cache_read: 0.5, cache_write: 1.0))

    mixed = split + Crig::Completion::Cost.from_total(1.0)
    mixed.total.should eq(4.75)
    {mixed.input, mixed.output, mixed.cache_read, mixed.cache_write}
      .should eq({nil, nil, nil, nil})

    partial = Crig::Completion::Cost.from_total(1.0).input(0.5) + split
    partial.input.should eq(1.5)
    partial.output.should be_nil
    partial.total.should eq(4.75)
  end

  it "omits unknown parts on the wire and reads them back as unknown" do
    total = JSON.parse(Crig::Completion::Cost.from_total(0.5).to_json)
    total.should eq(JSON.parse(%({"total":0.5})))
    Crig::Completion::Cost.from_json(total.to_json).should eq(Crig::Completion::Cost.from_total(0.5))

    split = Crig::Completion::Cost.from_parts(input: 1.0, output: 2.0, cache_read: 0.0, cache_write: 0.0)
    split.to_json.should eq(%({"input":1.0,"output":2.0,"cache_read":0.0,"cache_write":0.0,"total":3.0}))
    Crig::Completion::Cost.from_json(split.to_json).should eq(split)
  end

  # `total` is a plain `f64` in the pin's derive, so a document without one is
  # not a cost. The stdlib derive reports which field it could not read.
  it "refuses a cost with no total" do
    error = expect_raises(JSON::SerializableError) do
      Crig::Completion::Cost.from_json(%({"input":1.0}))
    end
    error.message.not_nil!.should contain("total")
  end
end

describe "Completion::Usage with a cost (v0.44)" do
  it "keeps its keys when no cost is reported" do
    usage = Crig::Completion::Usage.new(input_tokens: 4, output_tokens: 2, total_tokens: 6)

    JSON.parse(usage.to_json).should eq(JSON.parse(%({"input_tokens":4,"output_tokens":2,"total_tokens":6})))
    JSON.parse(Crig::Completion::Usage.new.to_json).should eq(JSON.parse("{}"))

    priced = usage.cost(Crig::Completion::Cost.from_total(0.5))
    value = JSON.parse(priced.to_json)
    value["cost"]["total"].as_f.should eq(0.5)
    Crig::Completion::Usage.from_json(priced.to_json).should eq(priced)
  end

  it "leaves token sums unchanged when no turn has a cost" do
    first = Crig::Completion::Usage.new(input_tokens: 3, cached_input_tokens: 1)
    second = Crig::Completion::Usage.new(input_tokens: 5, output_tokens: 2)

    sum = first + second
    sum.input_tokens.should eq(8)
    sum.cached_input_tokens.should eq(1)
    sum.output_tokens.should eq(2)
    sum.cost.should be_nil
    (Crig::Completion::Usage.new + Crig::Completion::Usage.new).should eq(Crig::Completion::Usage.new)
  end

  it "makes a summed cost unknown when one side reports none, and keeps it otherwise" do
    priced = Crig::Completion::Usage.new(input_tokens: 1).cost(Crig::Completion::Cost.from_total(0.5))
    other = Crig::Completion::Usage.new(input_tokens: 2).cost(Crig::Completion::Cost.from_total(0.25))

    (priced + other).cost.should eq(Crig::Completion::Cost.from_total(0.75))
    (priced + Crig::Completion::Usage.new(input_tokens: 2)).cost.should be_nil
    # A side that reports nothing at all is the identity, so it keeps the cost.
    (priced + Crig::Completion::Usage.new).cost.should eq(Crig::Completion::Cost.from_total(0.5))
    (Crig::Completion::Usage.new + priced).cost.should eq(Crig::Completion::Cost.from_total(0.5))
  end

  it "clears a cost with nil, and adds one in place" do
    priced = Crig::Completion::Usage.new(input_tokens: 1).cost(Crig::Completion::Cost.from_total(0.5))
    priced.cost(nil).cost.should be_nil

    total = Crig::Completion::Usage.new(input_tokens: 1).cost(Crig::Completion::Cost.from_total(0.5))
    total.add!(Crig::Completion::Usage.new(input_tokens: 2).cost(Crig::Completion::Cost.from_total(0.25)))
    total.cost.should eq(Crig::Completion::Cost.from_total(0.75))
    total.input_tokens.should eq(3)
  end
end
