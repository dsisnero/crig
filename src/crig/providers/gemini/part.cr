require "base64"

module Crig::Providers::Gemini
  struct Part
    getter thought : Bool?
    getter thought_signature : String?
    getter part : PartKind
    getter additional_params : JSON::Any?

    def initialize(
      @part : PartKind,
      @thought : Bool? = nil,
      @thought_signature : String? = nil,
      @additional_params : JSON::Any? = nil,
    )
    end

    def self.text(text : String) : self
      new(PartKind.text(text), thought: false)
    end

    # This part with `signature` recorded on it (the signature Gemini put on
    # an answer text, replayed from the text's own extras).
    def with_thought_signature(signature : String?) : self
      self.class.new(@part, thought: @thought, thought_signature: signature, additional_params: @additional_params)
    end

    def to_json(json : JSON::Builder) : Nil
      json.object do
        # A part states whether it is a thought even when that is `false`:
        # upstream serializes `thought: Some(false)` rather than omitting it
        # (see the pinned transcription body in
        # `gemini/transcription/tests.rs`).
        unless (thought = @thought).nil?
          json.field "thought", thought
        end
        if signature = @thought_signature
          json.field "thoughtSignature", signature
        end
        @part.to_json(json)
        if params = @additional_params
          params.as_h.each do |key, value|
            json.field key do
              value.to_json(json)
            end
          end
        end
      end
    end

    def self.new(pull : JSON::PullParser)
      thought = nil
      thought_signature = nil
      additional = {} of String => JSON::Any
      part_kind = nil

      pull.read_begin_object
      until pull.kind.end_object?
        key = pull.read_object_key
        case key
        when "thought"
          thought = pull.read_bool
        when "thoughtSignature"
          thought_signature = pull.read_string
        when "text", "inlineData", "functionCall", "functionResponse", "fileData", "executableCode", "codeExecutionResult"
          raw = build_single_field_json(key, pull)
          part_kind = PartKind.from_json(raw)
        else
          additional[key] = JSON::Any.new(pull)
        end
      end
      pull.read_end_object

      new(
        part_kind || raise(Crig::ProviderError.response("Gemini part missing payload")),
        thought: thought,
        thought_signature: thought_signature,
        additional_params: additional.empty? ? nil : JSON.parse(additional.to_json),
      )
    end

    private def self.build_single_field_json(key : String, pull : JSON::PullParser) : String
      String.build do |io|
        JSON.build(io) do |json|
          json.object do
            json.field key do
              json.raw(pull.read_raw)
            end
          end
        end
      end
    end
  end
end
