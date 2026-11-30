require "./wire_span"
require "../completion/source"

module Crig::Wire
  struct WireCitation
    property span : WireSpan?
    property sources : Array(Crig::Completion::Source)

    def initialize(@span : WireSpan?, @sources : Array(Crig::Completion::Source))
    end
  end
end
