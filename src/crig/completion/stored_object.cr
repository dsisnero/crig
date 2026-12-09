require "json"

module Crig::Completion
  # Stored-object dispatch retains raw field tokens until the selected type
  # reads them. A nested UInt64 never passes through JSON::Any's Int64 slot.
  struct StoredObject
    @fields = {} of String => String

    def initialize(pull : JSON::PullParser, error : String? = nil)
      if error && !pull.kind.begin_object?
        raise MessageError.new(error)
      end
      pull.read_object { |key| @fields[key] = pull.read_raw }
    end

    def raw(key : String) : String?
      @fields[key]?
    end

    def has_key?(key : String) : Bool
      @fields.has_key?(key)
    end

    # How many fields the object states, repeats collapsed as the last one.
    def size : Int32
      @fields.size
    end

    # Every field's name and raw token, in the object's order.
    def each(& : (String, String) ->) : Nil
      @fields.each { |name, raw| yield name, raw }
    end

    # The object's raw tokens as one document, without `key`: what a tagged
    # variant's payload needs when the tag that named it is not part of it.
    def without(key : String) : String
      JSON.build do |json|
        json.object do
          @fields.each do |name, raw|
            next if name == key

            json.field(name) { json.raw(raw) }
          end
        end
      end
    end

    def string?(key : String) : String?
      raw = @fields[key]? || return
      pull = JSON::PullParser.new(raw)
      pull.read_string if pull.kind.string?
    end

    def optional(key : String, type : T.class) : T? forall T
      raw = @fields[key]?
      return unless raw && raw != "null"
      T.from_json(raw)
    end

    def required(key : String, type : T.class, error : String? = nil) : T forall T
      raw = @fields[key]?
      unless raw
        raise error ? MessageError.new(error) : JSON::ParseException.new("missing stored field #{key}", 0, 0)
      end
      T.from_json(raw)
    rescue exception : JSON::Error
      raise error ? MessageError.new(error) : exception
    end

    def decode(type : T.class) : T forall T
      T.from_json(to_json)
    end

    def to_json(json : JSON::Builder) : Nil
      json.object do
        @fields.each do |key, raw|
          json.field(key) { json.raw(raw) }
        end
      end
    end
  end
end
