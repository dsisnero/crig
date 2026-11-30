require "./source_location"

module Crig::Completion
  struct Source
    include JSON::Serializable
    property location : SourceLocation
    @[JSON::Field(emit_null: false)]
    property title : String? = nil
    @[JSON::Field(emit_null: false)]
    property cited_text : String? = nil
    @[JSON::Field(emit_null: false)]
    property confidence : Float32? = nil

    def initialize(@location : SourceLocation)
    end

    {% for field, type in {title: String, cited_text: String, confidence: Float32} %}
      def {{ field }}(value : {{ type }}) : self
        copy = self
        copy.{{ field }} = value
        copy
      end
    {% end %}
  end
end
