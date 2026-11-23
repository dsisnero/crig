require "json"

module Crig
  module Completion
    # A tool name, never empty (upstream `message::ToolName`, #2689). A name is
    # what a tool call and the definition it answers share, so the two can only
    # line up if neither side can hold `""`.
    #
    # Upstream builds one through `ToolName::new`, which answers the
    # `EmptyToolName` marker for the empty string, and carries
    # `#[serde(try_from = "String")]`, so a decoded name is refused the same way.
    # The port states the refusal as `MessageError` (as it does for
    # `EmptyCallId`) from `#initialize` and from `#self.new(pull)`; a caller that
    # has already proven the name is not empty uses `ToolName.new` all the same,
    # because the check is one `empty?` and Crystal has no debug-only build for
    # upstream's `new_unchecked` (`docs/resuming.md` records that divergence).
    #
    # A name persists as a bare JSON string and compares by that string, so
    # `ToolName.new("add") == "add"`.
    #
    # Upstream's `PartialEq<ToolName> for str` also answers the reversed
    # comparison (`"add" == name`); Crystal resolves `String#==` before any type
    # could answer for it, so the comparison reads name-first in the port
    # (documented divergence — the port does not reopen `String`).
    struct ToolName
      include Comparable(ToolName)

      getter as_str : String

      # `name`, or a refusal when it names nothing.
      def initialize(name : String)
        raise MessageError.new("A tool name cannot be empty") if name.empty?

        @as_str = name
      end

      def self.from(name : String) : self
        new(name)
      end

      def self.from(name : ToolName) : self
        name
      end

      def to_s(io : IO) : Nil
        io << @as_str
      end

      # The name as a string. This is the same instance, so converting at a wire
      # boundary does not allocate.
      def to_s : String
        @as_str
      end

      def inspect(io : IO) : Nil
        io << "ToolName("
        @as_str.inspect(io)
        io << ')'
      end

      def ==(other : self) : Bool
        @as_str == other.as_str
      end

      def ==(other : String) : Bool
        @as_str == other
      end

      def hash(hasher)
        @as_str.hash(hasher)
      end

      def <=>(other : self) : Int32
        @as_str <=> other.as_str
      end

      def to_json(json : JSON::Builder) : Nil
        json.string(@as_str)
      end

      # A decoded name is checked like a built one: upstream's `try_from`
      # conversion runs on every deserialize, so a stored document cannot carry
      # a name that names nothing.
      def self.new(pull : JSON::PullParser) : self
        new(pull.read_string)
      end

      def self.from_json(string : String) : self
        new(JSON.parse(string).as_s)
      end

      def self.from_json(pull : JSON::PullParser) : self
        new(pull.read_string)
      end
    end
  end
end
