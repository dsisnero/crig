require "json"

module Crig::Completion
  # How an assistant turn ended (completion/message/native.rs). Failed turns
  # remain in history, but replay never sends them to a model.
  struct StopReason
    enum Kind
      Stop
      Length
      ToolUse
      Error
      Aborted
    end

    getter kind : Kind
    getter reason : String?

    private def initialize(@kind : Kind, @reason : String? = nil)
    end

    def self.stop : self
      new(Kind::Stop)
    end

    def self.length : self
      new(Kind::Length)
    end

    def self.tool_use : self
      new(Kind::ToolUse)
    end

    def self.error(reason : String) : self
      new(Kind::Error, reason)
    end

    def self.aborted(reason : String) : self
      new(Kind::Aborted, reason)
    end

    def failure? : Bool
      @kind.error? || @kind.aborted?
    end

    # Exhaustive matching is Crystal's guard for upstream's non_exhaustive.
    def to_json(json : JSON::Builder) : Nil
      case @kind
      in .stop?     then json.string("stop")
      in .length?   then json.string("length")
      in .tool_use? then json.string("tool_use")
      in .error?    then json.object { json.field "error", @reason }
      in .aborted?  then json.object { json.field "aborted", @reason }
      end
    end

    def self.new(pull : JSON::PullParser) : self
      value = JSON::Any.new(pull)
      case value.as_s?
      when "stop"     then stop
      when "length"   then length
      when "tool_use" then tool_use
      else
        if fields = value.as_h?
          if fields.size == 1
            if reason = fields["error"]?.try(&.as_s?)
              return error(reason)
            end
            if reason = fields["aborted"]?.try(&.as_s?)
              return aborted(reason)
            end
          end
        end
        raise JSON::ParseException.new("Invalid stop reason", 0, 0)
      end
    end
  end
end
