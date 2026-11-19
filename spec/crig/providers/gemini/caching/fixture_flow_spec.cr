require "../../../../spec_helper"

# Gemini's caching and usage paths against recorded documents (upstream
# `crates/rig-cassette/fixtures/cassettes/gemini/`): the bodies Google actually
# accepted and answered, rather than shapes this port invented. The flow below
# is one recorded run — create a cache, read it over SSE, delete it — plus one
# recorded unary reply whose usage names a cached prefix and reasoning.
module GeminiCachingFixtures
  def self.read(name : String) : JSON::Any
    JSON.parse(File.read(File.join(__DIR__, "..", "..", "..", "..", "fixtures", "v43", "gemini", name)))
  end
end

private def gemini_fixture_wire : Crig::Providers::Gemini::Wire::CachedContents
  Crig::Providers::Gemini::Wire::CachedContents.new(
    Crig::Providers::Gemini::GeminiConfig.new("test-key", "http://127.0.0.1:1"),
  )
end

# A transport that records what it was sent and answers with one recorded body.
private class GeminiFixtureTransport
  include Crig::Wire::Transport

  getter bodies = [] of String
  getter paths = [] of String

  def initialize(@reply : String)
  end

  def send(
    payload : Crig::Wire::Encoded,
    exchange : Crig::Wire::Exchange,
  ) : Crig::Wire::Opening(Crig::HttpClient::WireFrame)
    @bodies << String.new(payload.body.bytes || Bytes.empty)
    @paths << URI.parse(payload.request.resource).path
    Crig::Wire::Opening.ready(
      Crig::Wire::Opened(Crig::HttpClient::WireFrame).new([Crig::HttpClient::WireFrame.text(@reply)]),
    )
  end
end

# The recorded SSE reply's `data:` payloads, in order.
private def gemini_fixture_sse_events(reply : String) : Array(String)
  reply.split("\n\n").compact_map do |event|
    event.lines.find(&.starts_with?("data: ")).try(&.lchop("data: "))
  end
end

describe "Gemini caching and usage on recorded documents" do
  it "recreates the cache creation Google accepted" do
    flow = GeminiCachingFixtures.read("cached_stream_flow.json")
    recorded = flow["create"]["request"]
    instruction = recorded["systemInstruction"]["parts"][0]["text"].as_s

    encoded = gemini_fixture_wire.encode(
      Crig::Providers::Gemini::CachedContentRequest.create(
        Crig::Providers::Gemini::NewCachedContent.new(recorded["model"].as_s)
          .system_instruction(instruction)
          .expiry(Crig::Providers::Gemini::CacheExpiry.ttl(180.seconds)),
      ),
      Crig::Wire::Mode::Unary,
    )

    encoded.request.method.should eq("POST")
    encoded.request.path.should eq("/v1beta/cachedContents")
    # The recorded request is the whole body Google accepted: same model, same
    # duration form, same system instruction, and nothing the port added.
    JSON.parse(String.new(encoded.body.bytes.not_nil!)).should eq(recorded)
  end

  it "reads the cache the recorded reply names, at the size Google counted" do
    flow = GeminiCachingFixtures.read("cached_stream_flow.json")
    recorded = flow["create"]["reply"]

    answer = Crig::Driver::Model.new(
      gemini_fixture_wire,
      GeminiFixtureTransport.new(recorded.to_json),
    ).call(Crig::Providers::Gemini::CachedContentRequest.get(recorded["name"].as_s))

    content = answer.resource
    content.name.should eq(recorded["name"].as_s)
    content.model.should eq(recorded["model"].as_s)
    content.usage_metadata.not_nil!.total_token_count.should eq(
      recorded["usageMetadata"]["totalTokenCount"].as_i64,
    )
    content.expire_time.should eq(recorded["expireTime"].as_s)
  end

  it "takes the recorded cached read apart the way a cache decision does" do
    flow = GeminiCachingFixtures.read("cached_stream_flow.json")
    recorded = flow["read"]["request"]

    parsed = Crig::Providers::Gemini::Caching::RequestBody.parse(recorded.to_json.to_slice)
    parsed.not_nil!.has_cached_content?.should be_true
    # A request that reads a cache carries none of the prefix the cache owns.
    parsed.not_nil!.prefix.each(&.should(be_nil))
    parsed.not_nil!.contents.size.should eq(1)
    # The handle stays in the rest of the body, as upstream keeps it: a replay
    # skips it when it strips, and a request that already names one is not
    # cached again.
    parsed.not_nil!.rest.map(&.first).should eq(["cachedContent", "generationConfig", "safetySettings"])
  end

  it "leaves a recorded cached read to travel as it was sent" do
    flow = GeminiCachingFixtures.read("cached_stream_flow.json")
    recorded = flow["read"]["request"]
    body = recorded.to_json

    book = Crig::Providers::Gemini::Caching::CacheBook.new
      .with_clock(-> { 1_000_u64 })
    inner = GeminiFixtureTransport.new(flow["read"]["reply"].as_s)
    transport = Crig::Providers::Gemini::Caching::Transport.new(
      inner,
      Crig::Providers::Gemini::GeminiConfig.new("test-key", "http://127.0.0.1:1"),
      book,
    )

    transport.send(
      Crig::Wire::Encoded.new(
        HTTP::Request.new(
          "POST",
          "/v1beta/models/gemini-2.5-flash:streamGenerateContent?alt=sse&key=test-key",
        ),
        Crig::HttpClient::Framing::Whole,
        body: Crig::Wire::Body.new(body.to_slice),
      ),
      Crig::Wire::Exchange.new(Crig::Wire::Mode::Unary),
    ).open

    # A request that names its own cache is not auto-cached: one send, byte for
    # byte, and nothing planned or recorded.
    inner.bodies.should eq([body])
    inner.paths.should eq(["/v1beta/models/gemini-2.5-flash:streamGenerateContent"])
    book.events.should be_empty
  end

  it "maps the recorded streamed usage one way" do
    flow = GeminiCachingFixtures.read("cached_stream_flow.json")
    events = gemini_fixture_sse_events(flow["read"]["reply"].as_s)

    events.size.should eq(1)
    chunk = Crig::Providers::Gemini::StreamGenerateContentResponse.from_json(events.first)
    usage = chunk.usage_metadata.not_nil!.token_usage
    recorded = JSON.parse(events.first)["usageMetadata"]

    usage.input_tokens.should eq(1_087)
    usage.output_tokens.should eq(2)
    usage.total_tokens.should eq(1_089)
    # The cache served the whole prompt prefix, and the chunk reports no
    # thoughts token count, so reasoning stays unknown rather than reading
    # zero (upstream reports `Option` counters).
    usage.cached_input_tokens.should eq(1_081)
    usage.reasoning_tokens.should be_nil
    usage.total_tokens.should eq(recorded["totalTokenCount"].as_i64)
  end

  it "maps the recorded unary usage one way, reasoning included" do
    recorded = GeminiCachingFixtures.read("usage_unary.json")["reply"]

    usage = Crig::Providers::Gemini::GenerateContentResponse.from_json(recorded.to_json)
      .usage_metadata.not_nil!.token_usage

    # input is the prompt, output the candidates plus the thoughts.
    usage.input_tokens.should eq(recorded["usageMetadata"]["promptTokenCount"].as_i64)
    usage.output_tokens.should eq(
      recorded["usageMetadata"]["candidatesTokenCount"].as_i64 +
      recorded["usageMetadata"]["thoughtsTokenCount"].as_i64,
    )
    usage.cached_input_tokens.should eq(recorded["usageMetadata"]["cachedContentTokenCount"].as_i64)
    usage.reasoning_tokens.should eq(recorded["usageMetadata"]["thoughtsTokenCount"].as_i64)
    # The one-way mapping agrees with the total the provider itself reported.
    usage.total_tokens.should eq(recorded["usageMetadata"]["totalTokenCount"].as_i64)
  end

  it "deletes the cache the recorded flow created, on its acknowledgement" do
    flow = GeminiCachingFixtures.read("cached_stream_flow.json")
    recorded = flow["delete"]["reply"]

    transport = GeminiFixtureTransport.new(recorded.to_json)
    answer = Crig::Driver::Model.new(gemini_fixture_wire, transport)
      .call(Crig::Providers::Gemini::CachedContentRequest.delete("cachedContents/av029rfa4jzolku3i43w1fn5j7s5yu86lcpftzlk"))

    answer.kind.acknowledged?.should be_true
    answer.entries.should be_empty
    transport.paths.should eq(["/v1beta/cachedContents/av029rfa4jzolku3i43w1fn5j7s5yu86lcpftzlk"])
  end
end
