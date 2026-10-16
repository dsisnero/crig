require "../spec_helper"

# A whole-answer test operation for the wire reply core, mirroring the
# upstream `operation::Whole` doc example's `Echo` operation: its request is a
# string, it has no events, and the provider's end is its response.
class WireSpecEnd
  include JSON::Serializable

  getter text : String

  def initialize(@text : String)
  end
end

class WireSpecEcho < Crig::Wire::Operation
  alias Request = String
  alias Event = Crig::Wire::Infallible
  alias End = WireSpecEnd
  alias Response = WireSpecEnd
  alias Fold = Crig::Operation::Whole(WireSpecEcho)

  def fold(request : Request, call : Crig::Wire::Call) : Fold
    Fold.new
  end
end

alias WireSpecFold = Crig::Operation::Whole(WireSpecEcho)
alias WireSpecShared = Crig::Wire::Shared(WireSpecEcho, Crig::Wire::Infallible, WireSpecEnd, WireSpecFold)
alias WireSpecOut = Crig::Wire::Out(WireSpecEcho, Crig::Wire::Infallible, WireSpecEnd, WireSpecFold)
alias WireSpecJson = Crig::Wire::Json(WireSpecEcho, WireSpecEnd, WireSpecOut)

def wire_spec_shared : WireSpecShared
  WireSpecShared.new(WireSpecFold.new)
end
