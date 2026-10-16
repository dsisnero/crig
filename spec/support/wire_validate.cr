require "../spec_helper"
require "./wire_transport"

# An operation that rejects an empty request before it is encoded, mirroring
# the upstream driver test's `Guarded` operation.
class WireSpecGuardedOp < Crig::Wire::Operation
  alias Request = String
  alias Event = Crig::Wire::Infallible
  alias End = WireSpecStampedAnswer
  alias Response = WireSpecStampedAnswer
  alias Fold = WireSpecStampingFold(WireSpecGuardedOp)

  def fold(request : Request, call : Crig::Wire::Call) : Fold
    Fold.new
  end

  def validate(request : Request) : Nil
    raise Crig::Wire::RequestError.new("the request is empty") if request.empty?
  end
end

# The wire that addresses `WireSpecGuardedOp` over a whole-document reply.
class WireSpecGuardedWire
  include Crig::Wire::Wire

  alias Op = WireSpecGuardedOp
  alias Frame = Crig::HttpClient::WireFrame
  alias Payload = Crig::Wire::Encoded

  def describe : Crig::Wire::Descriptor
    Crig::Wire::Descriptor.new("guarded")
  end

  def encode(request : Op::Request, mode : Crig::Wire::Mode) : Payload
    Crig::Wire::Encoded.new(
      HTTP::Request.new("POST", "https://guarded.invalid/v1/messages"),
      Crig::HttpClient::Framing::Whole,
    )
  end

  def decoder : Crig::Wire::Decoder(Op, Tuple(Op::End, JSON::Any), Frame, Crig::Wire::Out(Op, Op::Event, Op::End, Op::Fold))
    Crig::Wire::Json(Op, Op::End, Crig::Wire::Out(Op, Op::Event, Op::End, Op::Fold)).new
  end
end

# A transport that counts the sends it is asked to perform.
class WireSpecCountingTransport
  include Crig::Wire::Transport

  getter sent : Int32

  def initialize(@frames : Array(Crig::HttpClient::WireFrame) = [Crig::HttpClient::WireFrame.text(%({"text":"hello"}))])
    @sent = 0
  end

  def send(payload : Crig::Wire::Encoded, exchange : Crig::Wire::Exchange) : Crig::Wire::Opening(Crig::HttpClient::WireFrame)
    @sent += 1
    Crig::Wire::Opening.ready(Crig::Wire::Opened(Crig::HttpClient::WireFrame).new(@frames))
  end
end
