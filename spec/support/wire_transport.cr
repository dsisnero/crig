require "../spec_helper"

# A whole-document response that carries the driver-written identity fields,
# so a stamping fold can surface them (mirroring upstream's modality folds in
# `operation/modality/tests.rs`).
class WireSpecStampedAnswer
  include JSON::Serializable

  property text : String

  @[JSON::Field(ignore: true)]
  property provider : String?

  @[JSON::Field(ignore: true)]
  property provider_request_id : String?

  @[JSON::Field(ignore: true)]
  property raw : JSON::Any?

  def initialize(@text : String = "", @provider : String? = nil, @provider_request_id : String? = nil, @raw : JSON::Any? = nil)
  end
end

# A fold that writes the driver's facts onto the response, as upstream's
# modality folds do.
class WireSpecStampingFold(Op)
  include Crig::Wire::Fold

  def absorb(_event : Op::Event) : Nil
  end

  def finish(end_value : Op::End, reply : Crig::Wire::Reply) : Op::Response
    end_value.provider = reply.provider
    end_value.provider_request_id = reply.provider_request_id
    end_value.raw = reply.raw
    end_value
  end
end

# A whole-document operation whose fold stamps the driver's facts.
class WireSpecDocOp < Crig::Wire::Operation
  alias Request = String
  alias Event = Crig::Wire::Infallible
  alias End = WireSpecStampedAnswer
  alias Response = WireSpecStampedAnswer
  alias Fold = WireSpecStampingFold(WireSpecDocOp)

  def fold(request : Request, call : Crig::Wire::Call) : Fold
    Fold.new
  end
end

# The wire that addresses `WireSpecDocOp` over a whole-document reply.
class WireSpecDocWire
  include Crig::Wire::Wire

  alias Op = WireSpecDocOp
  alias Frame = Crig::HttpClient::WireFrame
  alias Payload = Crig::Wire::Encoded

  include Crig::Wire::Document::Reassembling(Frame)

  def initialize(
    @reassembler : Crig::Wire::Document::Reassemble(Frame) = Crig::Wire::Document::Unreassembled(Frame).new,
  )
  end

  def describe : Crig::Wire::Descriptor
    Crig::Wire::Descriptor.new("echo").model("echo-1").capabilities(
      Crig::Wire::Capabilities.completion(Crig::Completion::ProviderCapabilities.new)
    )
  end

  def encode(request : Op::Request, mode : Crig::Wire::Mode) : Payload
    Crig::Wire::Encoded.new(
      HTTP::Request.new("POST", "https://echo.invalid/v1/messages"),
      Crig::HttpClient::Framing::Whole,
    )
  end

  def reassembler : Crig::Wire::Document::Reassemble(Frame)
    @reassembler
  end

  def decoder : Crig::Wire::Decoder(Op, Tuple(Op::End, JSON::Any), Frame, Crig::Wire::Out(Op, Op::Event, Op::End, Op::Fold))
    Crig::Wire::Json(Op, Op::End, Crig::Wire::Out(Op, Op::Event, Op::End, Op::Fold)).new
  end
end

# A reassembler that records every frame it absorbs, so a cell can see what the
# driver hands it and what it finishes with.
class WireSpecRecordingReassembler
  include Crig::Wire::Document::Reassemble(Crig::HttpClient::WireFrame)

  getter frames = [] of String

  def absorb(frame) : Nil
    @frames << frame.as_str
  end

  def finish : JSON::Any
    JSON.parse(%({"rebuilt": true, "frames": #{@frames.size}}))
  end
end

# A transport whose reply is ready when opened, carrying the facts the driver
# writes onto the response.
class WireSpecLocalTransport
  include Crig::Wire::Transport

  def initialize(
    @frames : Array(Crig::HttpClient::WireFrame),
    @request_id : String? = nil,
    @document : JSON::Any? = nil,
    @route : String = "",
  )
  end

  def send(payload : Crig::Wire::Encoded, exchange : Crig::Wire::Exchange) : Crig::Wire::Opening(Crig::HttpClient::WireFrame)
    opened = Crig::Wire::Opened(Crig::HttpClient::WireFrame).new(@frames)
      .with_request_id(@request_id)
      .with_route(@route)
    if document = @document
      opened = opened.with_document(document)
    end
    Crig::Wire::Opening.ready(opened)
  end
end

# A transport whose reply fails to open.
class WireSpecFailingTransport
  include Crig::Wire::Transport

  def initialize(@error : Exception)
  end

  def send(payload : Crig::Wire::Encoded, exchange : Crig::Wire::Exchange) : Crig::Wire::Opening(Crig::HttpClient::WireFrame)
    Crig::Wire::Opening(Crig::HttpClient::WireFrame).failed(@error)
  end
end
