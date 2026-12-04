require "../spec_helper"
require "./wire_completion"

# The independent vendor in upstream tests/out_of_tree_decoder.rs. Its frames
# are not HTTP frames; the decoder uses only public writer methods, while its
# document reads the same frames without touching decoder or fold internals.
module OutOfTreeSpec
  enum Kind
    Text
    Call
    Done
  end

  record Frame, kind : Kind, text : String = "", index : Int32 = 0,
    id : String? = nil, name : String? = nil, arguments : String = ""

  class VendorDocument
    include Crig::Wire::Document::Reassemble(Frame)

    @text = ""
    @calls = {} of Int32 => Hash(String, JSON::Any)
    @done = false

    def absorb(frame : Frame) : Nil
      case frame.kind
      in .text?
        @text += frame.text
      in .call?
        call = @calls[frame.index] ||= {} of String => JSON::Any
        if id = frame.id
          call["id"] = JSON::Any.new(id)
        end
        if name = frame.name
          call["name"] = JSON::Any.new(name)
        end
        arguments = call["arguments"]?.try(&.as_s) || ""
        call["arguments"] = JSON::Any.new(arguments + frame.arguments)
      in .done?
        @done = true
      end
    end

    def finish : JSON::Any
      JSON::Any.new({
        "text"  => JSON::Any.new(@text),
        "calls" => JSON::Any.new(@calls.values.map { |call| JSON::Any.new(call) }),
        "done"  => JSON::Any.new(@done),
      })
    end
  end

  class VendorDecoder < Crig::Wire::Decoder(Crig::Operation::Completion, Frame, Frame, CompletionSpecOut::Type)
    def initialize
      @indices = {} of Int32 => UInt64
    end

    def classify(frame : Frame) : Crig::Wire::WireEvent(Frame)
      Crig::Wire::WireEvent(Frame).known(frame)
    end

    def decode(event : Frame, writer : CompletionSpecOut::Type) : Crig::Wire::Flow
      frame = event
      case frame.kind
      in .text?
        writer.run(Crig::Operation::Block.text, frame.text)
      in .call?
        # The vendor's own index names the writer item once it is seen.
        index = @indices[frame.index] ||= writer.fresh_index
        writer.fragment(index, Crig::Operation::CallFragment.new(
          id: frame.id, name: frame.name, arguments: frame.arguments,
        ))
      in .done?
        writer.end_run
        # Upstream's finish_open: close buffered indices in their opening
        # order, including the call whose id arrived after its arguments.
        @indices.values.sort!.each { |index| writer.finish(index) }
        return writer.end(Crig::Operation::Finish.new(
          reason: Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::ToolCalls),
        ))
      end
      Crig::Wire::Flow::More
    end
  end

  struct Vendor
    include Crig::Wire::Wire

    alias Op = Crig::Operation::Completion
    alias Payload = Op::Request
    alias Frame = OutOfTreeSpec::Frame

    include Crig::Wire::Document::Reassembling(Frame)

    def describe : Crig::Wire::Descriptor
      Crig::Wire::Descriptor.new("vendor", api: "vendor.chat")
    end

    def encode(request : Payload, mode : Crig::Wire::Mode) : Payload
      request
    end

    def decoder : VendorDecoder
      VendorDecoder.new
    end

    def reassembler : Crig::Wire::Document::Reassemble(Frame)
      VendorDocument.new
    end
  end

  struct Recorded
    include Crig::Wire::Transport

    def send(payload : Vendor::Payload, exchange : Crig::Wire::Exchange) : Crig::Wire::Opening(Frame)
      # No whole document is reported: the driver must use the reassembler.
      Crig::Wire::Opening.ready(Crig::Wire::Opened(Frame).new([
        Frame.new(Kind::Text, text: "Adding "),
        Frame.new(Kind::Call, index: 0, name: "add", arguments: %({"a":)),
        Frame.new(Kind::Call, index: 1, id: "call_b", name: "multiply", arguments: %({"x":2,)),
        Frame.new(Kind::Text, text: "and multiplying."),
        Frame.new(Kind::Call, index: 0, arguments: %(1,"b":)),
        Frame.new(Kind::Call, index: 1, arguments: %("y":3})),
        Frame.new(Kind::Call, index: 0, id: "call_a", arguments: "2}"),
        Frame.new(Kind::Done),
      ]))
    end
  end
end
