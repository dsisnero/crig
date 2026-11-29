require "../spec_helper"
require "./wire_transport"

# A streaming fold: it concatenates the events it absorbs and stamps the
# driver's facts onto the provider's end.
class WireSpecStreamFold(Op)
  include Crig::Wire::Fold

  def initialize
    @absorbed = ""
  end

  def absorb(event : Op::Event) : Nil
    @absorbed += event
  end

  def finish(end_value : Op::End, reply : Crig::Wire::Reply) : Op::Response
    end_value.text = "#{@absorbed}#{end_value.text}"
    end_value.provider = reply.provider
    end_value.provider_request_id = reply.provider_request_id
    end_value.raw = reply.raw
    end_value
  end

  # What arrived so far: the provider's end when it came, else nothing yet.
  def partial(end_value : Op::End?, reply : Crig::Wire::Reply) : Op::Response
    answer = end_value || WireSpecStampedAnswer.new
    answer.text = "#{@absorbed}#{answer.text}"
    answer.provider = reply.provider
    answer.provider_request_id = reply.provider_request_id
    answer.raw = reply.raw
    answer
  end
end

# A streaming operation whose events are text fragments and whose end is the
# `"!"` marker.
class WireSpecStreamOp < Crig::Wire::Operation
  alias Request = String
  alias Event = String
  alias End = WireSpecStampedAnswer
  alias Response = WireSpecStampedAnswer
  alias Fold = WireSpecStreamFold(WireSpecStreamOp)

  def fold(request : Request, call : Crig::Wire::Call) : Fold
    Fold.new
  end
end

alias WireSpecStreamOut = Crig::Wire::Out(WireSpecStreamOp, String, WireSpecStampedAnswer, WireSpecStreamFold(WireSpecStreamOp))

# A text-fragment decoder: every frame is a `Known` fragment, `"stop"` ends
# the reply.
class WireSpecStreamDecoder < Crig::Wire::Decoder(WireSpecStreamOp, String, Crig::HttpClient::WireFrame, WireSpecStreamOut)
  def classify(frame : Crig::HttpClient::WireFrame) : Crig::Wire::WireEvent(String)
    Crig::Wire::WireEvent(String).known(frame.as_str)
  end

  def decode(event : String, writer : WireSpecStreamOut) : Crig::Wire::Flow
    if event == "stop"
      writer.end(WireSpecStampedAnswer.new("!"))
      Crig::Wire::Flow::Ended
    else
      writer.event(event)
      Crig::Wire::Flow::More
    end
  end
end

# The wire that addresses `WireSpecStreamOp`.
class WireSpecStreamWire
  include Crig::Wire::Wire

  alias Op = WireSpecStreamOp
  alias Frame = Crig::HttpClient::WireFrame

  include Crig::Wire::Document::Reassembling(Frame)

  # The reassembler this wire names: none by default (the transport's document
  # is the reply's), or the one a cell hands in.
  def initialize(@reassembler : Crig::Wire::Document::Reassemble(Frame) = Crig::Wire::Document::Unreassembled(Frame).new)
  end

  def reassembler : Crig::Wire::Document::Reassemble(Frame)
    @reassembler
  end

  alias Payload = Crig::Wire::Encoded

  def describe : Crig::Wire::Descriptor
    Crig::Wire::Descriptor.new("stream").model("stream-1")
  end

  def encode(request : Op::Request, mode : Crig::Wire::Mode) : Payload
    Crig::Wire::Encoded.new(
      HTTP::Request.new("POST", "https://stream.invalid/v1/chat"),
      Crig::HttpClient::Framing::Sse,
    )
  end

  def decoder : Crig::Wire::Decoder(Op, String, Frame, Crig::Wire::Out(Op, String, Op::End, Op::Fold))
    WireSpecStreamDecoder.new
  end
end

# A transport that counts how many times its reply was actually opened, so the
# driver's lazy opening can be observed.
class WireSpecStreamTransport
  include Crig::Wire::Transport

  getter opened_count : Int32
  getter payloads = [] of Crig::Wire::Encoded

  def initialize(@frames : Array(Crig::HttpClient::WireFrame), @request_id : String? = nil)
    @opened_count = 0
  end

  def send(payload : Crig::Wire::Encoded, exchange : Crig::Wire::Exchange) : Crig::Wire::Opening(Crig::HttpClient::WireFrame)
    @payloads << payload
    Crig::Wire::Opening(Crig::HttpClient::WireFrame).new(-> {
      @opened_count += 1
      Crig::Wire::Opened(Crig::HttpClient::WireFrame).new(@frames).with_request_id(@request_id)
    })
  end
end

def stream_frames(*texts : String) : Array(Crig::HttpClient::WireFrame)
  texts.map { |text| Crig::HttpClient::WireFrame.text(text) }.to_a
end

# The document an echo reply's frames add up to: the text of every delta, joined
# (upstream `driver/tests.rs`'s `EchoDocument`, in miniature).
class WireSpecEchoDocument
  include Crig::Wire::Document::Reassemble(Crig::HttpClient::WireFrame)

  @text : String?

  def initialize
    @text = nil
  end

  def absorb(frame : Crig::HttpClient::WireFrame) : Nil
    text = frame.as_str
    return if text == "stop"

    @text = (@text || "") + text
  end

  def finish : JSON::Any
    text = @text
    return JSON::Any.new(nil) if text.nil?

    JSON::Any.new({"type" => JSON::Any.new("message"), "text" => JSON::Any.new(text)})
  end
end
