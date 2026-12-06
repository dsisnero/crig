require "../../spec_helper"

# The option matrix (ported from `rig-cassette`'s `typed_options::option_matrix`
# golden and `TYPED_OPTIONS.md` §6, upstream v0.44 #2750): for every completion
# wire, each option set **alone** either changes the body exactly as its cell says
# or is refused as an `UnsupportedOption` naming that option.
#
# Unadopted wires refuse options until their provider phase supplies a mapping;
# adopted Anthropic, Cohere and Ollama rows state their actual mapped cells. The
# fake row below is what proves the comparing cells work — a `Send` that never
# reaches the body fails, an `Omit` passes only where the cell says "omit", and a
# `Place` shows up in the base's own write.
private alias Options = Crig::Completion::Options::GenerationOptions
private alias OptionFields = Crig::Completion::Options::OptionFields
private alias OptionMap = Crig::Completion::Options::OptionMap
private alias Mapping = Crig::Completion::Options::Mapping
private alias BaseInput = Crig::Completion::Options::BaseInput
private alias FinalBody = Crig::Completion::Options::FinalBody
private alias Request = Crig::Completion::Request::CompletionRequest
private alias Json = Hash(String, JSON::Any)

# What a cell says the wire does with one option set alone.
private enum MatrixCell
  # The baseline body with this object deep-merged in.
  Merge
  # The baseline body with this value pushed onto the array at the pointer.
  Push
  # The baseline body, unchanged: the provider's default already does what was asked.
  Omit
  # An `UnsupportedOption` naming the field and the provider.
  Refuse
end

private record MatrixExpectation,
  cell : MatrixCell,
  value : JSON::Any? = nil,
  pointer : String? = nil

private def matrix_merge(source : String) : MatrixExpectation
  MatrixExpectation.new(MatrixCell::Merge, value: JSON.parse(source))
end

private def matrix_push(pointer : String, source : String) : MatrixExpectation
  MatrixExpectation.new(MatrixCell::Push, value: JSON.parse(source), pointer: pointer)
end

private def matrix_omit : MatrixExpectation
  MatrixExpectation.new(MatrixCell::Omit)
end

private def matrix_refuse : MatrixExpectation
  MatrixExpectation.new(MatrixCell::Refuse)
end

# The eight options, each set alone, in `OptionMap` field order.
private def matrix_requests : Array({String, Request})
  base = Options.new
  pairs = {
    {"reasoning", base.reasoning(Crig::Completion::Options::Effort::High)},
    {"cache", base.cache(Crig::Completion::Options::CacheRetention::Short)},
    {"service_tier", base.service_tier(Crig::Completion::Options::ServiceTier::Default)},
    {"verbosity", base.verbosity(Crig::Completion::Options::Verbosity::Low)},
    {"parallel_tool_calls", base.parallel_tool_calls(false)},
    {"top_p", base.top_p(0.5)},
    {"seed", base.seed(7_u64)},
    {"stop", base.stop(["END"])},
  }
  requests = [] of {String, Request}
  pairs.each do |(option, options)|
    requests << {option, Request.new([Crig::Completion::Message.user("hi")], options: options)}
  end
  requests
end

# A deep copy, so a cell's expectation cannot change the shared baseline.
private def matrix_copy(body : Json) : Json
  JSON.parse(JSON::Any.new(body).to_json).as_h
end

private def matrix_body(wire, request : Request) : Json
  encoded = wire.encode(request, Crig::Wire::Mode::Unary)
  bytes = encoded.as(Crig::Wire::Encoded).body.bytes || raise "a completion wire's request carries no byte body"
  JSON.parse(String.new(bytes)).as_h
end

private def matrix_check(
  name : String,
  wire,
  baseline : Json,
  requests : Array({String, Request}),
  expectations : Array(MatrixExpectation),
) : Nil
  operation = Crig::Operation::Completion.new
  requests.each_with_index do |(option, request), index|
    expectation = expectations[index]
    case expectation.cell
    in .refuse?
      error = expect_raises(Crig::EncodeError, "`#{option}` is not supported by") do
        prepared = operation.prepare(request, wire)
        wire.encode(prepared, Crig::Wire::Mode::Unary)
      end
      refusal = error.into_provider_error.unsupported_option
      refusal.should_not be_nil, "#{name}: #{option}: expected an UnsupportedOption"
      refusal.not_nil!.option.should eq(option), "#{name}: #{option}: refused as another option"
    in .omit?
      matrix_body(wire, operation.prepare(request, wire)).should eq(baseline), "#{name}: #{option}: the body changed"
    in .merge?
      body = matrix_body(wire, operation.prepare(request, wire))
      expected = matrix_copy(baseline)
      Crig::Completion::Options::Merge.deep_merge(expected, expectation.value.not_nil!.as_h)
      body.should eq(expected), "#{name}: #{option}: the body is not the baseline with the mapped JSON"
    in .push?
      body = matrix_body(wire, operation.prepare(request, wire))
      expected = matrix_copy(baseline)
      matrix_pointer(expected, expectation.pointer.not_nil!).as_a << expectation.value.not_nil!
      body.should eq(expected), "#{name}: #{option}: the value never reached #{expectation.pointer}"
    end
  end
end

private def matrix_pointer(body : Json, pointer : String) : JSON::Any
  value = JSON::Any.new(body)
  pointer.split('/').reject(&.empty?).each do |segment|
    value = value.as_h[segment.gsub("~1", "/").gsub("~0", "~")]
  end
  value
end

# A wire that maps every option for real, so the matrix's comparing cells are
# exercised end to end: `reasoning` and `top_p` merge, `cache` places a marker in
# the base's own write, `verbosity` and `parallel_tool_calls` are omitted, `seed`
# and `stop` are refused.
private class MatrixSpecWire
  include Crig::Wire::Wire
  include Crig::Completion::Options::Mapper

  alias Op = Crig::Operation::Completion
  alias Frame = Crig::HttpClient::WireFrame

  include Crig::Wire::Document::Reassembling(Frame)

  # The spec wire's reply carries the transport's document and nothing
  # rebuilt (a completion wire states its own reassembler).
  def reassembler : Crig::Wire::Document::Reassemble(Frame)
    Crig::Wire::Document::Unreassembled(Frame).new
  end

  alias Payload = Crig::Wire::Encoded

  def describe : Crig::Wire::Descriptor
    Crig::Wire::Descriptor.new("matrix-spec").model("matrix-1")
  end

  def map_options(request : Request, fields : OptionFields) : OptionMap
    OptionMap.new(
      Mapping.of(fields.reasoning) { |_| Mapping.send(JSON.parse(%({"thinking":{"type":"enabled"}}))) },
      Mapping.of(fields.cache) { |_| Mapping.place },
      Mapping.of(fields.service_tier) { |_| Mapping.omit("the default") },
      Mapping.of(fields.verbosity) { |_| Mapping.omit("the default") },
      Mapping.of(fields.parallel_tool_calls) { |_| Mapping.omit("the default") },
      Mapping.of(fields.top_p) { |top_p| Mapping.send(JSON.parse(%({"top_p":#{top_p}}))) },
      Mapping.of(fields.seed) { |_| Mapping.unsupported("no seed field") },
      Mapping.of_stop(fields.stop) { |_| Mapping.unsupported("no stop sequences") },
    )
  end

  def encode(request : Op::Request, mode : Crig::Wire::Mode) : Payload
    body = FinalBody.request_params(self, request) do |input|
      base = JSON.parse(%({"model":"matrix-1","blocks":[{"type":"text"}]})).as_h
      if input.cache
        base["blocks"].as_a << JSON.parse(%({"type":"cache"}))
      end
      base
    end
    Crig::Wire::Encoded.new(
      HTTP::Request.new("POST", "https://matrix.invalid/v1/chat"),
      Crig::HttpClient::Framing::Sse,
      body: Crig::Wire::Body.new(body.into_body.to_slice),
    )
  end

  def decoder : Crig::Wire::Decoder(Op, Crig::Streaming::StreamEvent, Frame, CompletionSpecOut::Type)
    CompletionSpecDecoder.new
  end
end

ANTHROPIC_MATRIX_WIRE = Crig::Providers::Anthropic::AnthropicConfig.new("sk-test").completion("claude-haiku-4-5")
COHERE_MATRIX_WIRE    = Crig::Providers::Cohere::CohereConfig.new("test-key").completion("command-a-03-2025")
GEMINI_MATRIX_CONFIG  = Crig::Providers::Gemini::GeminiConfig.new("test-key")
OLLAMA_MATRIX_WIRE    = Crig::Providers::Ollama::OllamaConfig.new("http://localhost:11434").completion("llama3.1")
OPENAI_MATRIX_CONFIG  = Crig::Providers::OpenAI::OpenAIConfig.with_key(
  Crig::Providers::OpenAI::Wire::Dialects::OPENAI, "sk-test",
)

private MATRIX_WIRES = [
  {"gcp.gemini interaction resume", GEMINI_MATRIX_CONFIG.interaction("interaction-1")},
]

describe "the option matrix (v0.44 #2750)" do
  it "refuses every option on every completion wire until its provider phase maps it" do
    requests = matrix_requests
    expectations = Array.new(8) { matrix_refuse }

    MATRIX_WIRES.each do |(name, wire)|
      matrix_check(name, wire, {} of String => JSON::Any, requests, expectations)
    end
  end

  # OpenAI's own two endpoints, by the catalog's entry for `gpt-5.5`.
  it "maps OpenAI Chat Completions options" do
    wire = OPENAI_MATRIX_CONFIG.chat("gpt-5.5")
    baseline = matrix_body(wire, Request.new([Crig::Completion::Message.user("hi")]))
    expectations = [
      matrix_merge(%({"reasoning_effort":"high"})),
      # Its cache keeps 24 hours only, so `short` is refused.
      matrix_refuse,
      matrix_merge(%({"service_tier":"default"})),
      matrix_merge(%({"verbosity":"low"})),
      matrix_merge(%({"parallel_tool_calls":false})),
      # GPT-5.5 rejects `top_p`, and a reasoning model takes no `stop`.
      matrix_refuse,
      matrix_merge(%({"seed":7})),
      matrix_refuse,
    ]
    matrix_check("openai chat", wire, baseline, matrix_requests, expectations)
  end

  it "maps OpenAI Responses options" do
    wire = OPENAI_MATRIX_CONFIG.responses("gpt-5.5")
    baseline = matrix_body(wire, Request.new([Crig::Completion::Message.user("hi")]))
    expectations = [
      # A reasoning turn asks for its ciphertext, as the pinned rewrite does.
      matrix_merge(%({"reasoning":{"effort":"high"},"include":["reasoning.encrypted_content"]})),
      matrix_refuse,
      matrix_merge(%({"service_tier":"default"})),
      matrix_merge(%({"text":{"verbosity":"low"}})),
      matrix_merge(%({"parallel_tool_calls":false})),
      matrix_refuse,
      # Responses has no seed and no stop.
      matrix_refuse,
      matrix_refuse,
    ]
    matrix_check("openai responses", wire, baseline, matrix_requests, expectations)
  end

  it "maps Interactions options on its actual create route" do
    wire = GEMINI_MATRIX_CONFIG.interactions("gemini-2.5-flash")
    baseline = matrix_body(wire, Request.new([Crig::Completion::Message.user("hi")]))
    expectations = [matrix_refuse, matrix_omit, matrix_merge(%({"service_tier":"standard"})), matrix_refuse, matrix_refuse, matrix_refuse,
                    matrix_merge(%({"generation_config":{"seed":7}})), matrix_merge(%({"generation_config":{"stop_sequences":["END"]}}))]
    matrix_check("gemini Interactions", wire, baseline, matrix_requests, expectations)
  end

  it "maps Gemini GenerateContent options on the actual REST route" do
    wire = GEMINI_MATRIX_CONFIG.completion("gemini-2.5-flash")
    baseline = matrix_body(wire, Request.new([Crig::Completion::Message.user("hi")]))
    expectations = [matrix_refuse, matrix_omit, matrix_merge(%({"serviceTier":"standard"})), matrix_refuse, matrix_refuse,
                    matrix_merge(%({"generationConfig":{"topP":0.5}})), matrix_merge(%({"generationConfig":{"seed":7}})), matrix_merge(%({"generationConfig":{"stopSequences":["END"]}}))]
    matrix_check("gemini GenerateContent", wire, baseline, matrix_requests, expectations)
  end

  it "maps Anthropic options on its actual Messages route" do
    wire = ANTHROPIC_MATRIX_WIRE
    baseline = matrix_body(wire, Request.new([Crig::Completion::Message.user("hi")]))
    expectations = [matrix_refuse, matrix_merge(%({"cache_control":{"type":"ephemeral"}})), matrix_merge(%({"service_tier":"standard_only"})), matrix_refuse,
                    matrix_omit, matrix_merge(%({"top_p":0.5})), matrix_refuse, matrix_merge(%({"stop_sequences":["END"]}))]
    matrix_check("anthropic", wire, baseline, matrix_requests, expectations)
  end

  it "maps Cohere options on both actual routes" do
    [Crig::Providers::Cohere::ChatRoute::Native, Crig::Providers::Cohere::ChatRoute::Compatibility].each do |route|
      wire = COHERE_MATRIX_WIRE.with_route(route)
      baseline = matrix_body(wire, Request.new([Crig::Completion::Message.user("hi")]))
      expectations = Array.new(5) { matrix_refuse }
      expectations << matrix_merge(route.native? ? %({"p":0.5}) : %({"top_p":0.5}))
      expectations << matrix_merge(%({"seed":7}))
      expectations << matrix_merge(route.native? ? %({"stop_sequences":["END"]}) : %({"stop":["END"]}))
      matrix_check("cohere #{route}", wire, baseline, matrix_requests, expectations)
    end
  end

  it "maps Ollama generation options on both actual APIs" do
    native = Crig::Providers::Ollama::OllamaConfig.new.native_completion("qwen3")
    baseline = matrix_body(native, Request.new([Crig::Completion::Message.user("hi")]))
    expectations = [matrix_merge(%({"think":"high"})), matrix_refuse, matrix_refuse, matrix_refuse, matrix_refuse,
                    matrix_merge(%({"options":{"top_p":0.5}})), matrix_merge(%({"options":{"seed":7}})), matrix_merge(%({"options":{"stop":["END"]}}))]
    matrix_check("ollama native", native, baseline, matrix_requests, expectations)
    compatible = OLLAMA_MATRIX_WIRE
    baseline = matrix_body(compatible, Request.new([Crig::Completion::Message.user("hi")]))
    expectations = [matrix_merge(%({"reasoning_effort":"high"})), matrix_omit, matrix_refuse, matrix_refuse, matrix_refuse,
                    matrix_merge(%({"top_p":0.5})), matrix_merge(%({"seed":7})), matrix_merge(%({"stop":["END"]}))]
    matrix_check("ollama compatible", compatible, baseline, matrix_requests, expectations)
  end

  it "checks a mapped cell against the body the wire sends" do
    requests = matrix_requests
    expectations = [
      matrix_merge(%({"thinking":{"type":"enabled"}})),
      matrix_push("/blocks", %({"type":"cache"})),
      matrix_omit,
      matrix_omit,
      matrix_omit,
      matrix_merge(%({"top_p":0.5})),
      matrix_refuse,
      matrix_refuse,
    ]
    wire = MatrixSpecWire.new
    baseline = matrix_body(wire, Request.new([Crig::Completion::Message.user("hi")]))

    matrix_check("matrix-spec", wire, baseline, requests, expectations)
  end
end
