require "../spec_helper"
require "./wire_transport"

# An operation that rejects an empty request before it is encoded, mirroring
# the upstream driver test's `Guarded` operation. The wire it is served over is
# the real local wire (`Crig::Driver::Local`), as upstream's cell builds it.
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
    raise Crig::ProviderError.request("the request is empty") if request.empty?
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
