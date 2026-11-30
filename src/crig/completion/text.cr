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
      getter additional_params : JSON::Any?

      def initialize(@text : String, additional_params : JSON::Any? = nil)
        @additional_params = AdditionalParams.normalize(additional_params)
      end

      def self.new(pull : JSON::PullParser)
        text = ""
        add_params = nil.as(JSON::Any?)
        native = nil.as(Native?)
        citations = nil.as(Citations?)

        pull.read_object do |key|
          case key
          when "citations"         then citations = Citations.lenient(pull.read_raw)
          when "native"            then native = Native.lenient(JSON::Any.new(pull))
          when "text"              then text = pull.read_string
          when "additional_params" then add_params = JSON::Any.new(pull)
          else                          pull.skip
          end
        end

        value = new(text, add_params)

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
        if params = @additional_params
          json.field "additional_params", params
        end
      end
    end
  end
end

require "./text_citations"
