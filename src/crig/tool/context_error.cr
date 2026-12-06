module Crig::Tool
  # A `ToolContext` slot could not be read or written (upstream
  # `tool::context::ToolContextError`): the value was absent, it has no JSON
  # form, or the stored value does not decode as the requested type. The slot's
  # key and the failure that caused it stay reachable, so a host can report
  # either without parsing the message.
  abstract class ToolContextError < Exception
    # The slot: the key its value type occupies.
    getter key : String
    # The serialization or deserialization failure; nil when the slot was
    # simply absent.
    getter source : Exception?

    protected def initialize(@key : String, @source : Exception?, message : String)
      super(message)
    end

    # A required typed value was absent.
    class Missing < ToolContextError
      def initialize(key : String)
        super(key, nil, "required tool context value `#{key}` was not found")
      end
    end

    # A value could not be represented as JSON.
    class Encode < ToolContextError
      def initialize(key : String, source : Exception)
        super(key, source, "tool context value `#{key}` could not be encoded: #{ToolContextError.detail(source)}")
      end
    end

    # A stored value could not be decoded as the requested type.
    class Decode < ToolContextError
      def initialize(key : String, source : Exception)
        super(key, source, "tool context value `#{key}` could not be decoded: #{ToolContextError.detail(source)}")
      end
    end

    protected def self.detail(source : Exception) : String
      source.message || source.class.name
    end
  end
end
