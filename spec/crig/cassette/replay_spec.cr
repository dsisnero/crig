require "../../spec_helper"
require "file_utils"

# The cassette replay harness (upstream `rig-cassette`'s HTTP half, #2397,
# #2443): a recorded provider exchange is replayed through the production
# transport, so a decoder is exercised on the bytes the provider really sent.
# Slice A is the engine — reading, matching, replaying, and the three failures
# a session can hit.
private def cassette_chat_wire : Crig::Providers::OpenAI::Wire::Chat::ChatWire
  Crig::Providers::OpenAI::OpenAIConfig
    .with_key(Crig::Providers::OpenAI::Wire::Dialects::OPENAI, "sk-test")
    .chat("gpt-4.1-nano")
end

private def cassette_pong_request(streaming : Bool = false) : Crig::Completion::Request::CompletionRequest
  builder = Crig::Completion::Request::CompletionRequestBuilder
    .from_prompt("Reply with exactly the single word: pong")
    .model("gpt-4.1-nano")
    .temperature(0.0)
    .max_tokens(16)
  builder.build
end

private def cassette_model(recording : Crig::Cassette::Recording)
  Crig::Driver::Model.new(
    cassette_chat_wire,
    Crig::Driver::HttpTransport.new(Crig::Cassette::ReplayClient.new(recording)),
  )
end

describe Crig::Cassette do
  it "replays a recorded unary reply through the production transport" do
    Crig::Cassette.replay("openai/raw_capture_matrix/chat_raw_round_trips_typed") do |client, recording|
      response = cassette_model(recording).call(cassette_pong_request)

      response.choice.map { |part| part.text.try(&.text) }.compact.should eq(["pong"])
      response.usage.input_tokens.should eq(15)
      response.usage.output_tokens.should eq(1)
      response.usage.total_tokens.should eq(16)
      response.finish_reason.should eq(Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Stop))
      response.model.should eq("gpt-4.1-nano-2025-04-14")
      response.provider.should eq("openai")
      # The recorded reply's request id reaches the response through the same
      # header handling a live reply uses.
      response.provider_request_id.should eq("req_623f14c817824a04813633d95446e212")
      recording.verify!
    end
  end

  it "replays a recorded event stream through the streaming transport" do
    Crig::Cassette.replay("openai/raw_stream_capture_matrix/chat_stream_raw_round_trips_typed") do |_client, recording|
      stream = cassette_model(recording).stream(cassette_pong_request(streaming: true))
      while stream.next_item
      end
      response = stream.finish

      response.choice.map { |part| part.text.try(&.text) }.compact.should eq(["pong"])
      response.usage.input_tokens.should eq(15)
      response.usage.total_tokens.should eq(16)
      response.finish_reason.should eq(Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Stop))
      recording.verify!
    end
  end

  it "fails a request the cassette never recorded" do
    Crig::Cassette.replay("openai/raw_capture_matrix/chat_raw_round_trips_typed") do |_client, recording|
      request = Crig::Completion::Request::CompletionRequestBuilder
        .from_prompt("a prompt the recording never saw")
        .model("gpt-4.1-nano")
        .build

      error = expect_raises(Crig::Cassette::UnmatchedRequest) do
        cassette_model(recording).call(request)
      end

      error.message.not_nil!.should contain("chat_raw_round_trips_typed")
      error.message.not_nil!.should contain("POST")
      error.message.not_nil!.should contain("/v1/chat/completions")
      error.message.not_nil!.should contain("1 interaction")
    end
  end

  it "consumes each interaction once, so a repeat is unmatched" do
    Crig::Cassette.replay("openai/raw_capture_matrix/chat_raw_round_trips_typed") do |_client, recording|
      model = cassette_model(recording)
      model.call(cassette_pong_request).choice.size.should eq(1)

      expect_raises(Crig::Cassette::UnmatchedRequest) { model.call(cassette_pong_request) }
    end
  end

  it "resolves cassettes from a configurable directory" do
    directory = File.join(Dir.tempdir, "crig-cassette-#{Random::Secure.hex(6)}")
    Dir.mkdir_p(File.join(directory, "moved"))
    cassette = <<-YAML
      when:
        path: /v1/echo
        method: POST
        query_param: []
        header: []
        body: '{"hi":1}'
      then:
        status: 200
        header:
        - name: content-type
          value: application/json
        body: '{"ok":true}'
      YAML
    File.write(File.join(directory, "moved", "example.yaml"), cassette)

    begin
      Crig::Cassette.cassettes_dir.should eq(Crig::Cassette::CASSETTES_DIR)
      Crig::Cassette.cassettes_dir = directory
      Crig::Cassette.cassettes_dir.should eq(directory)

      recording = Crig::Cassette.load("moved/example")
      recording.name.should eq("example")
      recording.interactions.size.should eq(1)
      recording.interactions.first.request.path.should eq("/v1/echo")

      # An absolute path is taken as given, so one cassette can live anywhere.
      absolute = Crig::Cassette.load(File.join(directory, "moved", "example.yaml"))
      absolute.name.should eq("example")
    ensure
      Crig::Cassette.reset_cassettes_dir
      FileUtils.rm_rf(directory)
    end
  end

  it "prefers the port's own copy to the vendored corpus, and falls back to it" do
    # A recording the pinned release still carries resolves into the vendor tree.
    vendored = Crig::Cassette.path_for("openai/raw_capture_matrix/chat_raw_round_trips_typed")
    vendored.should start_with(Crig::Cassette::CASSETTES_DIR)
    File.exists?(vendored).should be_true

    # One the pin deleted resolves into `spec/cassettes`, which carries it.
    local = Crig::Cassette.path_for("openai/truncated_turn_matrix/chat_blocking_gpt_5_1_budget_exhausted")
    local.should start_with(Crig::Cassette::LOCAL_CASSETTES_DIR)
    File.exists?(local).should be_true
    File.exists?(File.join(Crig::Cassette::CASSETTES_DIR, "openai/truncated_turn_matrix")).should be_false
  end

  it "reads a matrix from the port's own copy when it carries one" do
    cells = Crig::Cassette.matrix("openai/truncated_turn_matrix")

    cells.size.should be >= 10
    cells.should contain("chat_blocking_gpt_5_1_budget_exhausted")
    # The vendored matrices still resolve where they always did.
    Crig::Cassette.matrix("openai/raw_capture_matrix").should_not be_empty
  end

  it "lets the environment point at another corpus" do
    begin
      ENV["CRIG_CASSETTE_ROOT"] = "/tmp/a-moved-corpus"
      Crig::Cassette.cassettes_dir.should eq("/tmp/a-moved-corpus")
      Crig::Cassette.path_for("openai/example").should eq("/tmp/a-moved-corpus/openai/example.yaml")

      # The setter wins over the environment.
      Crig::Cassette.cassettes_dir = "/tmp/a-scratch-corpus"
      Crig::Cassette.cassettes_dir.should eq("/tmp/a-scratch-corpus")
    ensure
      Crig::Cassette.reset_cassettes_dir
      ENV.delete("CRIG_CASSETTE_ROOT")
    end
  end

  it "reports a cassette it cannot read as a parse error" do
    directory = File.join(Dir.tempdir, "crig-cassette-#{Random::Secure.hex(6)}")
    Dir.mkdir_p(directory)
    File.write(File.join(directory, "broken.yaml"), "when: [unclosed\n")

    begin
      Crig::Cassette.cassettes_dir = directory

      # Malformed YAML and an absent file are both harness errors, not a bare
      # `YAML::ParseException`/`IO::Error` escaping into a cell.
      expect_raises(Crig::Cassette::ParseError, /cannot parse cassette .*broken\.yaml/) do
        Crig::Cassette.load("broken")
      end
      expect_raises(Crig::Cassette::ParseError, /cannot read cassette/) do
        Crig::Cassette.load("absent")
      end
    ensure
      Crig::Cassette.reset_cassettes_dir
      FileUtils.rm_rf(directory)
    end
  end

  it "reports the interactions a session leaves unread" do
    recording = Crig::Cassette.load("openai/raw_capture_matrix/chat_raw_round_trips_typed")

    error = expect_raises(Crig::Cassette::UnconsumedInteractions) { recording.verify! }

    error.message.not_nil!.should contain("chat_raw_round_trips_typed")
    error.message.not_nil!.should contain("1 of 1 interaction")
    recording.unconsumed.size.should eq(1)
  end
end
