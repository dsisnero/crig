require "./citations"

module Crig
  module Completion
    struct Text
      @[JSON::Field(emit_null: false)]
      property native : Native? = nil

      @[JSON::Field(key: "citations", emit_null: false)]
      @stored_citations : Citations? = nil

      include JSON::Serializable

      property text : String

      def initialize(@text : String)
      end

      def self.new(pull : JSON::PullParser)
        object = StoredObject.new(pull, "Text must be a JSON object")
        text = object.required("text", String, "Text requires text")
        native = object.raw("native").try { |raw| Native.lenient(raw) }
        citations = object.raw("citations").try { |raw| Citations.lenient(raw) }
        value = new(text)

        value.native = native
        value.stored_citations = citations
        value.check_citations

        value
      end

      protected setter stored_citations

      def self.from(text : String) : self
        new(text)
      end

      # The text's fields, for a document that tags them with its own `type`
      # (a user or assistant part, or a tool result's content).
      def write_fields(json : JSON::Builder) : Nil
        if native = @native
          json.field "native", native
        end
        json.field "text", @text
        json.field "citations", @stored_citations if @stored_citations
      end
    end
  end
end

require "./text_citations"
