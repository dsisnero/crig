require "json"

module Crig::Completion
  # An item with no canonical meaning; only its producing API interprets it.
  struct Opaque
    include JSON::Serializable

    getter item : JSON::Any
    getter? replay : Bool

    def initialize(@item : JSON::Any, @replay : Bool)
    end

    def kind : String?
      @item.as_h?.try(&.["type"]?).try(&.as_s?)
    end
  end
end
