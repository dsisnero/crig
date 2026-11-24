require "json"

module Crig
  module Completion
    module Options
      # The typed view of a reply's provider document (upstream `ReplyExtras`,
      # v0.44 #2750). An includer reads itself from the reply's `raw` through its
      # own `self.from_reply(api, raw)`; `reply_field` is the one reader a view
      # goes through, so an absent, null or empty-list value reads as nil rather
      # than as a shape error.
      #
      # Every includer's `from_reply` is exercised by the conformance walk in
      # `spec/crig/completion/provider_extension_spec.cr`, which is the port's
      # statement of upstream's trait bound.
      module ReplyExtras
      end

      # The value at the JSON pointer `pointer` in a reply document, or nil when
      # it is absent, null or an empty list — which a unary body may state where
      # the document a stream rebuilds omits it. The one reader every extras view
      # goes through.
      def self.reply_field(raw : JSON::Any, pointer : String) : JSON::Any?
        value = pointer_read(raw, pointer)
        return if value.nil? || value.raw.nil?

        array = value.as_a?
        return if array && array.empty?

        value
      end

      # The string at `pointer`, or nil when absent. A field of another shape is
      # an error, as upstream's `Deserialize` makes it.
      def self.reply_text(raw : JSON::Any, pointer : String) : String?
        value = reply_field(raw, pointer)
        return unless value
        return value.as_s if value.raw.is_a?(String)

        raise JSON::ParseException.new("#{pointer} is a string", 0, 0)
      end

      # The array at `pointer`, or nil when absent. A field of another shape is
      # an error, as upstream's `Deserialize` makes it.
      def self.reply_array(raw : JSON::Any, pointer : String) : Array(JSON::Any)?
        value = reply_field(raw, pointer)
        return unless value
        return value.as_a if value.raw.is_a?(Array)

        raise JSON::ParseException.new("#{pointer} is an array", 0, 0)
      end

      # The number at `pointer` as a `Float64`, or nil when absent. A whole number
      # reads as its float, because a provider may state either; a field of another
      # shape is an error, as upstream's `Deserialize` makes it.
      def self.reply_number(raw : JSON::Any, pointer : String) : Float64?
        value = reply_field(raw, pointer)
        return unless value
        return value.as_f if value.raw.is_a?(Float64)
        return value.as_i.to_f if value.raw.is_a?(Int64)

        raise JSON::ParseException.new("#{pointer} is a number", 0, 0)
      end

      # The boolean at `pointer`, or nil when absent. A field of another shape is
      # an error, as upstream's `Deserialize` makes it.
      def self.reply_bool(raw : JSON::Any, pointer : String) : Bool?
        value = reply_field(raw, pointer)
        return unless value
        return value.as_bool if value.raw.is_a?(Bool)

        raise JSON::ParseException.new("#{pointer} is a boolean", 0, 0)
      end

      # The object at `pointer` as a string-keyed map, or nil when absent. A field
      # of another shape is an error, as upstream's `Deserialize` makes it.
      def self.reply_object(raw : JSON::Any, pointer : String) : Hash(String, JSON::Any)?
        value = reply_field(raw, pointer)
        return unless value
        return value.as_h if value.raw.is_a?(Hash)

        raise JSON::ParseException.new("#{pointer} is an object", 0, 0)
      end

      # The value at `pointer` read as `type`, or nil when absent. A field of
      # another shape is an error, as upstream's `Deserialize` makes it.
      def self.reply_typed(raw : JSON::Any, pointer : String, type : T.class) : T? forall T
        value = reply_field(raw, pointer)
        return unless value

        T.from_json(value.to_json)
      end

      # The value at `pointer` (`/a/b`), or nil when any step is absent.
      def self.pointer_read(raw : JSON::Any, pointer : String) : JSON::Any?
        path = pointer.lstrip('/')
        return if path.empty?

        current = raw
        path.split('/').reject(&.empty?).each do |key|
          if object = current.as_h?
            value = object[key]?
            return unless value

            current = value
          elsif array = current.as_a?
            # A numeric segment indexes an array, as JSON pointers do:
            # `/choices/0/message/executed_tools`.
            index = key.to_i?
            return unless index

            value = array[index]?
            return unless value

            current = value
          else
            return
          end
        end
        current
      end
    end
  end
end
