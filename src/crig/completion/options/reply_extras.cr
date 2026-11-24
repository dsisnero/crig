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
