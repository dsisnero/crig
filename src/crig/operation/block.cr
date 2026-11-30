module Crig::Operation
  # The canonical kind of an indexed provider item (operation/completion.rs::Block).
  struct Block
    enum Kind
      Text
      Reasoning
      Call
      Image
      Opaque
    end

    getter kind : Kind
    getter id : String?
    getter name : String
    getter image : Crig::Completion::Image?
    getter? redacted : Bool
    getter? local : Bool
    getter? replay : Bool

    private def initialize(@kind : Kind, @id : String? = nil, @name : String = "", @image : Crig::Completion::Image? = nil, @redacted : Bool = false, @replay : Bool = false, @local : Bool = false)
    end

    def self.text : self
      new(Kind::Text)
    end

    def self.reasoning(redacted : Bool = false) : self
      new(Kind::Reasoning, redacted: redacted)
    end

    def self.call(id : String, name : String, *, local : Bool = false) : self
      new(Kind::Call, id: id, name: Crig::Completion::ToolName.new(name).to_s, local: local)
    end

    def self.image(image : Crig::Completion::Image) : self
      new(Kind::Image, image: image)
    end

    def self.opaque(replay : Bool) : self
      new(Kind::Opaque, replay: replay)
    end

    # A fragment may open a call before its name or id arrives.
    def self.pending_call : self
      new(Kind::Call)
    end
  end
end
