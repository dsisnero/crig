require "../../../support/cohere_native"

# Pinned native streaming.rs::usage_of; raw counters stay optional.
describe "Cohere usage normalization" do
  it "reports each token half without inventing a total" do
    mapped = Crig::Providers::Cohere::Wire::ChatFields.usage(JSON.parse(%({"tokens":{"output_tokens":5}})))
    mapped.input_tokens.should be_nil
    mapped.output_tokens.should eq(5)
    mapped.total_tokens.should be_nil
  end

  it "keeps an empty token block unknown" do
    mapped = Crig::Providers::Cohere::Wire::ChatFields.usage(JSON.parse(%({"tokens":{}})))
    mapped.input_tokens.should be_nil
    mapped.output_tokens.should be_nil
    mapped.total_tokens.should be_nil
  end

  it "falls back to billed units as the pinned native reader requires" do
    mapped = Crig::Providers::Cohere::Wire::ChatFields.usage(JSON.parse(%({"billed_units":{"input_tokens":135,"output_tokens":24}})))
    mapped.input_tokens.should eq(135)
    mapped.output_tokens.should eq(24)
    mapped.total_tokens.should eq(159)
  end

  it "preserves cached input even when no token counts accompany it" do
    Crig::Providers::Cohere::Wire::ChatFields.usage(JSON.parse(%({"cached_tokens":112,"tokens":{}}))).cached_input_tokens.should eq(112)
  end

  it "uses token counts ahead of billable counts in both driver modes" do
    usage = JSON.parse(%({"cached_tokens":3,"tokens":{"input_tokens":10,"output_tokens":5},"billed_units":{"input_tokens":2,"output_tokens":1}}))
    whole = CohereNative.reply(usage: usage)
    [false, true].each do |streamed|
      response = CohereNative.decode([whole], streamed)
      response.usage.input_tokens.should eq(10)
      response.usage.output_tokens.should eq(5)
      response.usage.total_tokens.should eq(15)
      response.usage.cached_input_tokens.should eq(3)
    end
  end

  it "leaves all counts unknown when a native terminal carries no usage" do
    response = CohereNative.decode([JSON.parse(%({"type":"message-end","delta":{"finish_reason":"COMPLETE"}}))], true)
    response.usage.input_tokens.should be_nil
    response.usage.output_tokens.should be_nil
    response.usage.total_tokens.should be_nil
  end
end

# Pinned `providers/cohere/streaming.rs::{usage_of,billed_of}` read `u64`
# counters. A counter past the signed range is a number `JSON::Any` cannot hold,
# so it is read from the tokens its wire stated; a total that would pass the
# unsigned maximum saturates.
describe "Cohere full-width usage" do
  it "keeps a full-width count exact and saturates the derived total" do
    maximal = UInt64::MAX
    raw = Crig::JSONUtils.parse_full_width(
      %({"tokens":{"input_tokens":#{maximal}},"billed_units":{"output_tokens":2},"cached_tokens":#{maximal - 1}})
    )
    mapped = Crig::Providers::Cohere::Wire::ChatFields.usage(raw)
    mapped.input_tokens.should eq(maximal)
    mapped.output_tokens.should eq(2)
    mapped.total_tokens.should eq(maximal)
    mapped.cached_input_tokens.should eq(maximal - 1)
  end

  it "reads a counter into the reply's own usage without failing the frame" do
    maximal = UInt64::MAX
    body = %({"id":"resp_1","message":{"content":[{"type":"text","text":"Dock Seven."}]},"finish_reason":"COMPLETE","usage":{"tokens":{"input_tokens":#{maximal - 1},"output_tokens":3}}})
    transport = WireSpecStreamTransport.new([Crig::HttpClient::WireFrame.text(body)])
    driver = Crig::Driver::Model.new(CohereNative.wire, transport)
    decoded = driver.call(CohereNative.request)
    decoded.usage.input_tokens.should eq(maximal - 1)
    decoded.usage.output_tokens.should eq(3)
    decoded.usage.total_tokens.should eq(maximal)
  end
end
