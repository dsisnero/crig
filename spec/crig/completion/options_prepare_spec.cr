require "../../spec_helper"

# Every refused generation option is reported before a wire encodes (upstream
# `Completion::prepare` calling `options::check`, v0.44 #2750): a request the wire
# cannot honour reaches no encoder and no transport, whatever its encoder does —
# the merge reports at encode time for a wire that uses it, and this door covers
# the SDK-shaped and local wires that build their own body.
private alias Options = Crig::Completion::Options::GenerationOptions
private alias OptionFields = Crig::Completion::Options::OptionFields
private alias OptionMap = Crig::Completion::Options::OptionMap
private alias Mapping = Crig::Completion::Options::Mapping
private alias Request = Crig::Completion::Request::CompletionRequest

private def prepare_request(options : Options) : Request
  Request.new([Crig::Completion::Message.user("hi")], options: options)
end

# A completion wire that refuses `stop` and maps nothing else, counting the
# encode calls so a cell can prove the refusal happened before the encoder ran.
private class PrepareSpecWire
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

  @@encoded = 0

  def self.encoded_count : Int32
    @@encoded
  end

  def self.reset : Nil
    @@encoded = 0
  end

  def describe : Crig::Wire::Descriptor
    Crig::Wire::Descriptor.new("prepare-spec").model("prepare-1")
  end

  def map_options(request : Request, fields : OptionFields) : OptionMap
    OptionMap.new(
      Mapping.nothing, Mapping.nothing, Mapping.nothing, Mapping.nothing,
      Mapping.nothing, Mapping.nothing, Mapping.nothing,
      Mapping.of_stop(fields.stop) { |_| Mapping.unsupported("no stop sequences") },
    )
  end

  def encode(request : Op::Request, mode : Crig::Wire::Mode) : Payload
    @@encoded += 1
    Crig::Wire::Encoded.new(
      HTTP::Request.new("POST", "https://prepare.invalid/v1/chat"),
      Crig::HttpClient::Framing::Sse,
    )
  end

  def decoder : Crig::Wire::Decoder(Op, Crig::Streaming::StreamEvent, Frame, CompletionSpecOut::Type)
    CompletionSpecDecoder.new
  end
end

private def prepare_model(
  wire : PrepareSpecWire = PrepareSpecWire.new,
) : Crig::Driver::Model(PrepareSpecWire, WireSpecStreamTransport)
  Crig::Driver::Model.new(wire, WireSpecStreamTransport.new(stream_frames("start", "hi", "end")))
end

describe "a completion's option check before encode (v0.44 #2750)" do
  it "fails a refused option on a unary call without encoding" do
    PrepareSpecWire.reset
    model = prepare_model

    # The driver classifies the refusal as the request failure it is.
    error = expect_raises(Crig::ProviderError) do
      model.call(prepare_request(Options.new.stop(["END"])))
    end

    error.unsupported_option.not_nil!.option.should eq("stop")
    PrepareSpecWire.encoded_count.should eq(0)
  end

  it "fails a refused option on a streamed call without encoding" do
    PrepareSpecWire.reset
    model = prepare_model

    # A streamed call surfaces the encode failure itself (the unary path
    # classifies it as the request failure it becomes), and nothing was encoded.
    error = expect_raises(Crig::EncodeError) do
      model.stream(prepare_request(Options.new.stop(["END"])))
    end

    error.into_provider_error.unsupported_option.not_nil!.option.should eq("stop")
    PrepareSpecWire.encoded_count.should eq(0)
  end

  it "sends a request whose refused option the policy ignores" do
    PrepareSpecWire.reset
    model = prepare_model

    model.call(
      prepare_request(
        Options.new.stop(["END"]).on_unsupported(
          Crig::Completion::Options::OnUnsupported::Ignore,
        ),
      ),
    )

    PrepareSpecWire.encoded_count.should eq(1)
  end

  it "passes a wire that maps no options" do
    # `CompletionSpecWire` is a completion wire without `Options::Mapper`, so the
    # operation's check has nothing to ask it.
    transport = WireSpecStreamTransport.new(stream_frames("start", "hi", "end"))
    model = Crig::Driver::Model.new(CompletionSpecWire.new, transport)

    model.call(prepare_request(Options.new.stop(["END"]))).should_not be_nil
  end

  it "fails a set option the wire answers with nothing, before encode" do
    PrepareSpecWire.reset
    operation = Crig::Operation::Completion.new
    # A request carrying an option the wire above does not answer at all.
    request = prepare_request(Options.new.seed(1_u64))

    error = expect_raises(Crig::EncodeError) do
      operation.prepare(request, PrepareSpecWire.new)
    end

    error.message.to_s.should contain("`seed`")
    PrepareSpecWire.encoded_count.should eq(0)
  end
end
