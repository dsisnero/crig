require "../../spec_helper"

# The one merge of a completion body (ported from `completion/options/tests.rs`
# and `options/merge.rs`, upstream v0.44 #2750): a wire's own encoding of the
# request, then the mapped options, then `additional_params` as the wire places
# them. `FinalBody.request_params` is the only builder, and `#into_body` the only
# way to the bytes.
private alias Options = Crig::Completion::Options::GenerationOptions
private alias OptionFields = Crig::Completion::Options::OptionFields
private alias OptionMap = Crig::Completion::Options::OptionMap
private alias Mapping = Crig::Completion::Options::Mapping
private alias BaseInput = Crig::Completion::Options::BaseInput
private alias RawAt = Crig::Completion::Options::RawAt
private alias FinalBody = Crig::Completion::Options::FinalBody
private alias Effort = Crig::Completion::Options::Effort
private alias Json = Hash(String, JSON::Any)

private def merge_json(source : String) : JSON::Any
  JSON.parse(source)
end

private def merge_object(source : String) : Json
  merge_json(source).as_h
end

private def merge_request(
  options : Options,
  additional_params : JSON::Any? = nil,
) : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(
    [Crig::Completion::Message.user("hi")],
    additional_params: additional_params,
    options: options,
  )
end

# The base builder of every cell below: the request's own sampling and its tools.
# A raw `additional_params.tools` arrives through `raw_tools` and is appended after
# the request's own, as upstream's base builders do.
private def merge_base(input : BaseInput) : Json
  body = merge_object(%({"sampling":{"temperature":0.5,"top_p":1.0},"cached":false,"tools":[{"name":"rig"}]}))
  body["cached"] = JSON::Any.new(!input.cache.nil?)
  tools = body["tools"].as_a
  input.raw_tools.each { |tool| tools << tool }
  body
end

# A wire whose answer for each option is fixed: `reasoning` sent, `cache` placed,
# `service_tier`/`verbosity`/`parallel_tool_calls` omitted because the provider's
# default already does what was asked, `top_p` and `seed` sent, `stop` refused.
private class MergeSpecWire
  include Crig::Completion::Options::Mapper

  getter provider : String

  def initialize(@provider = "fake")
  end

  def describe : Crig::Wire::Descriptor
    Crig::Wire::Descriptor.new(@provider, "fake-1")
  end

  def map_options(
    request : Crig::Completion::Request::CompletionRequest,
    fields : OptionFields,
  ) : OptionMap
    OptionMap.new(
      Mapping.of(fields.reasoning) { |_| Mapping.send(merge_json(%({"thinking":{"type":"enabled"}}))) },
      Mapping.of(fields.cache) { |_| Mapping.place },
      Mapping.of(fields.service_tier) { |_| Mapping.omit("the default") },
      Mapping.of(fields.verbosity) { |_| Mapping.omit("the default") },
      Mapping.of(fields.parallel_tool_calls) { |_| Mapping.omit("the default") },
      Mapping.of(fields.top_p) { |top_p| Mapping.send(merge_json(%({"sampling":{"top_p":#{top_p}}}))) },
      Mapping.of(fields.seed) { |seed| Mapping.send(merge_json(%({"sampling":{"seed":#{seed}}}))) },
      Mapping.of_stop(fields.stop) { |_| Mapping.unsupported("no stop sequences") },
    )
  end
end

# A wire that breaks the mapping contract in the one way its answer names.
private class BrokenMergeSpecWire
  include Crig::Completion::Options::Mapper

  def initialize(@answer : Symbol)
  end

  def describe : Crig::Wire::Descriptor
    Crig::Wire::Descriptor.new("fake", "fake-1")
  end

  def map_options(
    request : Crig::Completion::Request::CompletionRequest,
    fields : OptionFields,
  ) : OptionMap
    six_nothing = [
      Mapping.nothing, Mapping.nothing, Mapping.nothing, Mapping.nothing,
      Mapping.nothing, Mapping.nothing,
    ]
    top_p, seed = case @answer
                  when :always_top_p
                    {Mapping.send(merge_json(%({"top_p":0.5}))), Mapping.nothing}
                  when :nothing_for_set
                    {Mapping.nothing, Mapping.nothing}
                  when :not_object
                    {Mapping.send(merge_json("0.5")), Mapping.nothing}
                  when :place_seed
                    {Mapping.nothing, Mapping.place}
                  else
                    {Mapping.nothing, Mapping.nothing}
                  end
    OptionMap.new(
      six_nothing[0], six_nothing[1], six_nothing[2], six_nothing[3],
      six_nothing[4], top_p, seed, six_nothing[5],
    )
  end
end

describe "the completion body merge (v0.44 #2750)" do
  it "ranks the base, then the mapped options, then additional_params" do
    request = merge_request(
      Options.new.top_p(0.5).seed(7_u64),
      merge_json(%({"sampling":{"seed":9},"tools":[{"name":"raw"}],"user":null})),
    )

    body = FinalBody.request_params(MergeSpecWire.new, request) { |input| merge_base(input) }

    # The mapped `top_p` overrides the base's, `additional_params` overrides the
    # mapped `seed`, and the caller's tools are appended rather than replacing.
    body.pointer("/sampling/top_p").should eq(merge_json("0.5"))
    body.pointer("/sampling/temperature").should eq(merge_json("0.5"))
    body.pointer("/sampling/seed").should eq(merge_json("9"))
    body["tools"].should eq(merge_json(%([{"name":"rig"},{"name":"raw"}])))
    body["user"].should eq(merge_json("null"))
  end

  it "reports a refused option as an error under the default policy" do
    error = expect_raises(Crig::EncodeError) do
      FinalBody.request_params(MergeSpecWire.new, merge_request(Options.new.stop(["END"]))) do |input|
        merge_base(input)
      end
    end

    refusal = error.into_provider_error.unsupported_option.not_nil!
    refusal.option.should eq("stop")
    refusal.provider.should eq("fake")
    refusal.model.should eq("fake-1")
    refusal.reason.should eq("no stop sequences")
  end

  it "warns and skips a refused option under Ignore" do
    request = merge_request(
      Options.new.stop(["END"]).seed(3_u64).on_unsupported(
        Crig::Completion::Options::OnUnsupported::Ignore,
      ),
    )

    body = FinalBody.request_params(MergeSpecWire.new, request) { |input| merge_base(input) }

    body.pointer("/sampling/seed").should eq(merge_json("3"))
    # The refused option was not sent, and the rest of the body is untouched.
    body.pointer("/stop").should be_nil
  end

  it "fails a set option the wire answers with nothing" do
    error = expect_raises(Crig::EncodeError) do
      FinalBody.request_params(BrokenMergeSpecWire.new(:nothing_for_set), merge_request(Options.new.seed(1_u64))) do |input|
        merge_base(input)
      end
    end

    error.message.to_s.should contain("`seed`")
    error.into_provider_error.unsupported_option.should be_nil
  end

  it "fails an option the wire answers although the request does not set it" do
    error = expect_raises(Crig::EncodeError) do
      FinalBody.request_params(BrokenMergeSpecWire.new(:always_top_p), merge_request(Options.new)) do |input|
        merge_base(input)
      end
    end

    error.message.to_s.should contain("fake answered the option `top_p`, which the request does not set")
  end

  it "fails a Send that is not an object and a Place outside cache" do
    not_object = expect_raises(Crig::EncodeError) do
      FinalBody.request_params(BrokenMergeSpecWire.new(:not_object), merge_request(Options.new.top_p(0.5))) do |input|
        merge_base(input)
      end
    end
    not_object.message.to_s.should contain("not a JSON object for the option `top_p`")

    placed = expect_raises(Crig::EncodeError) do
      FinalBody.request_params(BrokenMergeSpecWire.new(:place_seed), merge_request(Options.new.seed(1_u64))) do |input|
        merge_base(input)
      end
    end
    placed.message.to_s.should contain("only `cache` places markers")
  end

  it "reaches the base builder with the cache the mapping honoured" do
    body = FinalBody.request_params(
      MergeSpecWire.new,
      merge_request(Options.new.cache(Crig::Completion::Options::CacheRetention::Long)),
    ) { |input| merge_base(input) }

    body["cached"].should eq(merge_json("true"))
  end

  it "places the raw layer where the wire says" do
    raw = merge_json(%({"keep_alive":"5m","num_ctx":4096,"options":{"seed":1}}))
    request = merge_request(Options.new, raw)

    split = FinalBody.request_params(MergeSpecWire.new, request, RawAt.split(["keep_alive"], "options")) do |_input|
      merge_object(%({"options":{"temperature":0.1}}))
    end
    split["keep_alive"].should eq(merge_json(%("5m")))
    split["options"].should eq(merge_json(%({"temperature":0.1,"num_ctx":4096,"seed":1})))

    under = FinalBody.request_params(MergeSpecWire.new, request, RawAt.under("/additionalModelRequestFields")) do |_input|
      merge_object("{}")
    end
    under["additionalModelRequestFields"].should eq(raw)

    ignored = FinalBody.request_params(
      MergeSpecWire.new,
      request,
      RawAt.ignored("the gateway rejects pass-through parameters"),
    ) do |_input|
      merge_object("{}")
    end
    ignored.empty?.should be_true
  end

  it "reads the merged layers through param, above the wire's own encoding" do
    wire = MergeSpecWire.new
    request = merge_request(Options.new.reasoning(Effort::High))

    Crig::Completion::Options::Merge.param(wire, request, "thinking").should eq(
      merge_json(%({"type":"enabled"})),
    )
    Crig::Completion::Options::Merge.param(wire, request, "seed").should be_nil

    request = merge_request(Options.new.reasoning(Effort::High), merge_json(%({"thinking":{"type":"disabled"}})))
    Crig::Completion::Options::Merge.param(wire, request, "thinking").should eq(
      merge_json(%({"type":"disabled"})),
    )
  end

  # Only the merge builds a body: upstream states that with a module-private
  # field, Crystal with a private constructor, which is pinned at the source.
  it "lets only request_params build a body" do
    options_dir = File.join(__DIR__, "..", "..", "..", "src", "crig", "completion", "options")
    File.read(File.join(options_dir, "final_body.cr")).should contain("private def initialize")

    Dir.glob(File.join(__DIR__, "..", "..", "..", "src", "**", "*.cr")).each do |file|
      next if file.ends_with?("final_body.cr")

      File.read(file).should_not contain("FinalBody.new")
    end
  end
end
