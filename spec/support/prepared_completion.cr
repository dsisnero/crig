require "../spec_helper"

module PreparedParity
  alias C = Crig::Completion
  alias H = C::History

  class Target
    include H::ReplayTarget
    property routed : H::ReplayTarget?
    getter api : C::Api
    getter model : String

    def initialize(api : String = "prepared.api", @model : String = "target-model")
      @api = C::Api.new(api)
    end

    def provider : String
      "prepared"
    end

    def accepts(model : String) : H::Accepts
      H::Accepts::TEXT
    end

    def map_options(request : C::Request::CompletionRequest, fields : C::Options::OptionFields) : C::Options::OptionMap
      refuse_unmapped_options(fields, provider)
    end

    def binds_context?(model : String) : Bool
      true
    end

    def route(request : C::Request::CompletionRequest) : H::ReplayTarget?
      @routed
    end
  end

  class Decoder < Crig::Wire::Decoder(Crig::Operation::Completion, Crig::Streaming::StreamEvent, Crig::HttpClient::WireFrame, CompletionSpecOut::Type)
    @index : UInt64? = nil

    def initialize(@finish : Crig::Operation::Finish)
    end

    def classify(frame : Crig::HttpClient::WireFrame) : Crig::Wire::WireEvent(Crig::Streaming::StreamEvent)
      event = Crig::Streaming::StreamEvent.text(Crig::Streaming::Part.of(0), frame.as_str)
      Crig::Wire::WireEvent(Crig::Streaming::StreamEvent).known(event)
    end

    def decode(event : Crig::Streaming::StreamEvent, writer : CompletionSpecOut::Type) : Crig::Wire::Flow
      text = event.text || ""
      if text == "start"
        index = writer.fresh_index
        @index = index
        writer.open(index, Crig::Operation::Block.text, JSON::Any.new(nil))
      elsif text == "end"
        writer.finish(@index || raise "index")
        writer.end(@finish)
        return Crig::Wire::Flow::Ended
      else
        writer.push((@index || raise "index"), text)
      end
      Crig::Wire::Flow::More
    end
  end

  class Wire
    include Crig::Wire::Wire
    include Crig::Wire::Document::Reassembling(Crig::HttpClient::WireFrame)
    alias Op = Crig::Operation::Completion
    alias Frame = Crig::HttpClient::WireFrame
    alias Payload = Crig::Wire::Encoded
    getter encoded = [] of Op::Request
    getter target : Target

    def initialize(@target : Target = Target.new, @finish : Crig::Operation::Finish = Crig::Operation::Finish.new(reason: C::FinishReason.from_wire("stop"), response_id: "response-1", model: "reported-model"))
    end

    def describe : Crig::Wire::Descriptor
      Crig::Wire::Descriptor.new("prepared", model: "wire-model", api: "legacy.api").replay(@target)
    end

    def reassembler : Crig::Wire::Document::Reassemble(Frame)
      Crig::Wire::Document::Unreassembled(Frame).new
    end

    def encode(request : Op::Request, mode : Crig::Wire::Mode) : Payload
      @encoded << request
      Crig::Wire::Encoded.new(HTTP::Request.new("POST", "https://prepared.invalid/chat"), Crig::HttpClient::Framing::Sse)
    end

    def decoder : Crig::Wire::Decoder(Op, Crig::Streaming::StreamEvent, Frame, CompletionSpecOut::Type)
      Decoder.new(@finish)
    end
  end

  def self.model(wire : Wire, *frames : String)
    Crig::Driver::Model.new(wire, WireSpecStreamTransport.new(stream_frames(*frames)))
  end
end
