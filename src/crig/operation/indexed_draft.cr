require "./block"
require "./arguments"

module Crig::Operation
  # One provider item held open by the indexed completion writer.
  class IndexedDraft
    getter part : Crig::Streaming::Part
    getter block : Block
    property item : JSON::Any
    property text : String = ""
    property id : String?
    property? local : Bool
    property name : String
    property image : Crig::Completion::Image?
    property? started : Bool = false
    getter arguments : Arguments = Arguments.new
    property streamed : Int32 = 0
    property citations : Array(Crig::Wire::WireCitation) = [] of Crig::Wire::WireCitation

    def initialize(@part : Crig::Streaming::Part, @block : Block, @item : JSON::Any)
      @id = @block.id
      @local = @block.local?
      @name = @block.name
      @image = @block.image
    end

    def part_kind : Crig::Streaming::PartKind
      case @block.kind
      in .text?      then Crig::Streaming::PartKind::Text
      in .reasoning? then Crig::Streaming::PartKind::Reasoning
      in .call?      then Crig::Streaming::PartKind::ToolCall
      in .image?     then Crig::Streaming::PartKind::Image
      in .opaque?    then Crig::Streaming::PartKind::Opaque
      end
    end
  end
end
