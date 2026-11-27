module Crig::Completion
  # The ordered blocks of one assistant turn, with their route and stop.
  struct AssistantMessage
    include JSON::Serializable

    getter content : Array(AssistantContent)
    @[JSON::Field(emit_null: false)]
    property origin : Origin?
    @[JSON::Field(emit_null: false)]
    property stop : StopReason?

    def initialize(@content : Array(AssistantContent) = [] of AssistantContent, @origin : Origin? = nil, @stop : StopReason? = nil)
    end

    def self.rolled_back(origin : Origin?, content : Array(AssistantContent)) : self
      new(content, origin, StopReason.tool_use)
    end

    def self.aborted(origin : Origin?, content : Array(AssistantContent), reason : String) : self
      new(content, origin, StopReason.aborted(reason))
    end

    def with_content(content : Array(AssistantContent)) : self
      self.class.new(content, @origin, @stop)
    end

    def with_origin(origin : Origin?) : self
      self.class.new(@content, origin, @stop)
    end

    def with_stop(stop : StopReason?) : self
      self.class.new(@content, @origin, stop)
    end

    def tool_calls : Array(ToolCall)
      @content.compact_map(&.tool_call)
    end
  end
end
