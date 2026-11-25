require "../spec_helper"

# A whole-document wire for the frame-fed driver, mirroring the upstream
# driver tests' `Echo` wire in miniature: it addresses `WireSpecEcho`, frames
# its reply as one `WireFrame`, and decodes it with the `Json` decoder.
class WireSpecEchoWire
  include Crig::Wire::Wire

  alias Op = WireSpecEcho
  alias Frame = Crig::HttpClient::WireFrame

  include Crig::Wire::Document::Reassembling(Frame)

  # The spec wire's reply carries the transport's document and nothing
  # rebuilt (a completion wire states its own reassembler).
  def reassembler : Crig::Wire::Document::Reassemble(Frame)
    Crig::Wire::Document::Unreassembled(Frame).new
  end

  alias Payload = Crig::Wire::Encoded

  def describe : Crig::Wire::Descriptor
    Crig::Wire::Descriptor.new("echo").model("echo-1").capabilities(
      Crig::Wire::Capabilities.completion(Crig::Completion::ProviderCapabilities.new)
    )
  end

  def encode(request : Op::Request, mode : Crig::Wire::Mode) : Payload
    body = Crig::Wire::Body.new(%({"messages":1}).to_slice)
    Crig::Wire::Encoded.new(
      HTTP::Request.new("POST", "https://echo.invalid/v1/messages"),
      Crig::HttpClient::Framing::Whole,
      body: body,
    )
  end

  def decoder : Crig::Wire::Decoder(Op, Tuple(Op::End, JSON::Any), Frame, Crig::Wire::Out(Op, Op::Event, Op::End, Op::Fold))
    WireSpecJson.new
  end
end

# A fold that records the driver's reply, so the driver-written facts can be
# observed (upstream's modality folds stamp them onto the response).
class WireSpecRecordingFold(Op)
  include Crig::Wire::Fold

  property last_reply : Crig::Wire::Reply?

  def initialize
    @last_reply = nil
  end

  def absorb(_event : Op::Event) : Nil
  end

  def finish(end_value : Op::End, reply : Crig::Wire::Reply) : Op::Response
    @last_reply = reply
    end_value
  end
end

alias WireSpecRecordingShared = Crig::Wire::Shared(WireSpecEcho, Crig::Wire::Infallible, WireSpecEnd, WireSpecRecordingFold(WireSpecEcho))

def wire_spec_recording_shared(fold : WireSpecRecordingFold(WireSpecEcho)) : WireSpecRecordingShared
  WireSpecRecordingShared.new(fold)
end
