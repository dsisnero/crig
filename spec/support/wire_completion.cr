require "../spec_helper"
require "./wire_transport"

# A decode failure a spec stream raises, standing in for an upstream
# `MockStreamEvent::error`. Its class is what a relay must keep.
class WireSpecStreamFailure < Exception
end

# The writer type of `CompletionSpecWire`'s decoder.
class CompletionSpecOut
  alias Type = Crig::Wire::Out(
    Crig::Operation::Completion,
    Crig::Streaming::StreamEvent,
    Crig::Operation::Finish,
    Crig::Operation::Turn,
  )
end

# A completion wire whose frames are commands: `start` opens a text part,
# `end` closes it with a usage count and `Finish`,
# `boom` fails the decode with a plain failure, `fail` with the unified
# provider error (upstream `MockStreamEvent::error`), and any other frame is a
# text fragment.
class CompletionSpecDecoder < Crig::Wire::Decoder(
  Crig::Operation::Completion,
  Crig::Streaming::StreamEvent,
  Crig::HttpClient::WireFrame,
  CompletionSpecOut::Type,
)
  def initialize
    @index = nil.as(UInt64?)
  end

  def classify(frame : Crig::HttpClient::WireFrame) : Crig::Wire::WireEvent(Crig::Streaming::StreamEvent)
    event = case frame.as_str
            when "start"
              Crig::Streaming::StreamEvent.start(Crig::Streaming::Part.of(0), Crig::Streaming::PartKind::Text)
            else
              Crig::Streaming::StreamEvent.text(Crig::Streaming::Part.of(0), frame.as_str)
            end
    Crig::Wire::WireEvent(Crig::Streaming::StreamEvent).known(event)
  end

  def decode(event : Crig::Streaming::StreamEvent, writer : CompletionSpecOut::Type) : Crig::Wire::Flow
    case event.event
    in .start?
      index = writer.fresh_index
      @index = index
      writer.open(index, Crig::Operation::Block.text, JSON::Any.new(nil))
    in .text?
      text = event.text || return Crig::Wire::Flow::More
      index = @index || raise "the reply wrote text before its part started"
      case text
      when "end"
        writer.finish(index)
        writer.end(Crig::Operation::Finish.new(
          usage: Crig::Completion::Usage.new(total_tokens: 3_u64),
          reason: Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Stop),
          response_id: "msg_1",
        ))
        return Crig::Wire::Flow::Ended
      when "boom"
        raise WireSpecStreamFailure.new("provider down")
      when "fail"
        raise Crig::ProviderError.provider("provider down")
      else
        writer.push(index, text)
      end
    in .reasoning?, .arguments?, .end?
    end
    Crig::Wire::Flow::More
  end
end

# The completion wire that addresses `CompletionSpecDecoder`.
class CompletionSpecWire
  include Crig::Wire::Wire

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
    Crig::Wire::Descriptor.new("completion-spec").model("spec-1")
  end

  def encode(request : Op::Request, mode : Crig::Wire::Mode) : Payload
    Crig::Wire::Encoded.new(
      HTTP::Request.new("POST", "https://completion.invalid/v1/chat"),
      Crig::HttpClient::Framing::Sse,
    )
  end

  def decoder : Crig::Wire::Decoder(Op, Crig::Streaming::StreamEvent, Frame, CompletionSpecOut::Type)
    CompletionSpecDecoder.new
  end
end
