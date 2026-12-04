require "./stored_object"

module Crig::Completion
  # Provider ids, signatures and encrypted payloads belong to native, never
  # to the portable reasoning projection.
  struct Reasoning
    getter text : String
    getter? redacted : Bool
    property native : Native? = nil

    def initialize(@text : String, @redacted : Bool = false)
    end

    def write_fields(json : JSON::Builder) : Nil
      json.field "text", @text
      json.field "redacted", true if @redacted
      json.field "native", @native if @native
    end

    def to_json(json : JSON::Builder) : Nil
      json.object { write_fields(json) }
    end

    def self.new(pull : JSON::PullParser) : self
      object = StoredObject.new(pull, "Reasoning must be a JSON object")
      text = object.required("text", String, "Reasoning requires text")
      redacted = object.has_key?("redacted") ? object.required("redacted", Bool, "Reasoning redacted must be a boolean") : false
      value = new(text, redacted)
      value.native = object.raw("native").try { |metadata| Native.lenient(metadata) }
      value
    end
  end
end
