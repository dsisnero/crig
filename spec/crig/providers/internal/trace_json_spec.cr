require "../../../spec_helper"

# Trace logging (upstream `providers/internal/mod.rs`'s `LogTarget` +
# `trace_json`): an encoded completions request is pretty-printed under rig's
# completions target, and nothing is formatted — or even read — while the target
# is off. Upstream spells the `tracing` targets `rig::completions` and
# `rig::streaming`; Crystal's `Log` names a source as a dotted hierarchy, so the
# port's targets are `rig.completions` and `rig.streaming`.
private alias Internal = Crig::Providers::Internal
private alias LogTarget = Crig::Providers::Internal::LogTarget

# Capture what `source` logs, optionally raising it to `level` first, for the
# duration of the block. The source's backend and level are process-wide, so
# both are restored however the block ends.
private def with_log_capture(source : String, level : Log::Severity? = nil, &)
  log = Log.for(source)
  backend = Log::MemoryBackend.new
  saved_backend = log.backend
  saved_level = log.level
  log.backend = backend
  log.level = level if level
  begin
    yield backend
  ensure
    log.backend = saved_backend
    log.level = saved_level
  end
end

private def trace_body : JSON::Any
  JSON.parse(%({"model":"gpt-4.1-mini","messages":[{"role":"user","content":"hi"}]}))
end

describe "rig's trace targets (upstream `internal::trace_json`)" do
  it "prints a request body as labelled, pretty JSON under the completions target" do
    with_log_capture("rig.completions", :trace) do |backend|
      Internal.trace_json(LogTarget::Completions, "OpenAI Chat Completions request", trace_body)

      backend.entries.size.should eq(1)
      message = backend.entries.first.message
      message.starts_with?("OpenAI Chat Completions request: {").should be_true
      # Pretty-printed, not the one-line wire body: a trace is read, not parsed.
      message.should contain(%(\n  "model": "gpt-4.1-mini"))
      JSON.parse(message.lchop("OpenAI Chat Completions request: ")).should eq(trace_body)
    end
  end

  it "writes nothing while the target is not enabled" do
    # An unconfigured source logs nothing at all, and an explicitly-off one
    # (`:info`) writes no trace either: the helper leaves `Trace` to the host.
    with_log_capture("rig.completions") do |backend|
      Internal.trace_json(LogTarget::Completions, "OpenAI Chat Completions request", trace_body)
      backend.entries.should be_empty
    end

    with_log_capture("rig.completions", :info) do |backend|
      Internal.trace_json(LogTarget::Completions, "OpenAI Chat Completions request", trace_body)

      backend.entries.should be_empty
    end
  end

  it "keeps each target on a source of its own" do
    with_log_capture("rig.streaming", :trace) do |backend|
      Internal.trace_json(LogTarget::Completions, "completions", trace_body)
      backend.entries.should be_empty

      Internal.trace_json(LogTarget::Streaming, "streaming", trace_body)
      backend.entries.size.should eq(1)
      backend.entries.first.message.starts_with?("streaming: {").should be_true
    end
  end

  it "reads a body held as text only when the target is enabled" do
    # A wire that keeps its body as JSON text hands it over as-is. Off, the text
    # is never parsed — an off target cannot fail on a body it does not read.
    with_log_capture("rig.completions", :info) do |backend|
      Internal.trace_json(LogTarget::Completions, "not json at all", "{not json")
      backend.entries.should be_empty
    end

    with_log_capture("rig.completions", :trace) do |backend|
      Internal.trace_json(LogTarget::Completions, "Ollama completion request", %({"model":"llama3","stream":false}))

      backend.entries.size.should eq(1)
      JSON.parse(backend.entries.first.message.lchop("Ollama completion request: ")).should eq(
        JSON.parse(%({"model":"llama3","stream":false}))
      )
    end
  end
end

describe "the wires that trace" do
  it "traces the request a Cohere chat wire encoded" do
    config = Crig::Providers::Cohere::CohereConfig.new("cohere-test-key")
    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [Crig::Completion::Message.user("Write a description of the ocean.")],
      max_tokens: 4_i64,
    )

    with_log_capture("rig.completions", :trace) do |backend|
      encoded = Crig::Providers::Cohere::NativeChat.new(config, "command-a-03-2025").encode(request, Crig::Wire::Mode::Unary)

      backend.entries.size.should eq(1)
      logged = backend.entries.first.message
      logged.starts_with?("Cohere chat request: {").should be_true
      # The trace states the body that was sent, byte for byte.
      JSON.parse(logged.lchop("Cohere chat request: ")).should eq(
        JSON.parse(String.new(encoded.body.bytes.not_nil!))
      )
    end
  end

  it "traces a daemon body a wire kept as text" do
    config = Crig::Providers::Ollama::OllamaConfig.new(base_url: "http://localhost:11434", api_key: "")
    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [Crig::Completion::Message.user("hi")],
    )

    with_log_capture("rig.completions", :trace) do |backend|
      encoded = config.completion("llama3").encode(request, Crig::Wire::Mode::Unary)

      backend.entries.size.should eq(1)
      logged = backend.entries.first.message
      logged.starts_with?("Ollama completion request: {").should be_true
      JSON.parse(logged.lchop("Ollama completion request: ")).should eq(
        JSON.parse(String.new(encoded.body.bytes.not_nil!))
      )
    end
  end
end
