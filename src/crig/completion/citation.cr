require "./source"
require "./span"

module Crig::Completion
  struct Citation
    include JSON::Serializable
    @[JSON::Field(emit_null: false)]
    property span : Span? = nil
    property sources : Array(Source) = [] of Source

    def initialize(sources : Enumerable(Source))
      @sources = sources.to_a
    end
  end
end
