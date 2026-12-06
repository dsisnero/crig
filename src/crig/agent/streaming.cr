require "./stream_completion_call"

module Crig
  # The result of an executed (or hook-skipped) call.
  struct StreamToolResult
    getter tool_name : String
    getter tool_call_id : String?
    getter result : String

    def initialize(@tool_name : String, @result : String, @tool_call_id : String? = nil)
    end
  end

  struct StreamDone
    getter response : PromptResponse

    def initialize(@response : PromptResponse)
    end
  end

  # The model calls the turn routes to execution, reported when the turn
  # commits (upstream `MultiTurnStreamItem::ToolCall`, one item per call).
  struct StreamToolCalls
    getter calls : Array(Completion::ToolCall)

    def initialize(@calls : Array(Completion::ToolCall))
    end
  end

  struct StreamToolExecutionCommitted
    getter calls : Array(Completion::ToolCall)
    getter tool_results : Array(Completion::UserContent)

    def initialize(@calls : Array(Completion::ToolCall), @tool_results : Array(Completion::UserContent))
    end
  end

  # The completed model turn was rejected by a hook for retry (upstream
  # `MultiTurnStreamItem::ModelTurnRetried`): the items emitted for it were
  # provisional.
  struct StreamModelTurnRetried
    getter turn : Int32

    def initialize(@turn : Int32)
    end
  end

  struct StreamError
    getter error : Exception

    def initialize(@error : Exception)
    end
  end

  # One item of a run's stream. The provider's own items are forwarded as the
  # core `Item(StreamEvent)` vocabulary (upstream `MultiTurnStreamItem`'s
  # `StreamAssistantItem` payload), beside the calls, results and lifecycle
  # markers the turn reports.
  alias DriveItem = Streaming::Item(Streaming::StreamEvent) |
                    StreamCompletionCall |
                    StreamToolResult |
                    StreamToolCalls |
                    StreamToolExecutionCommitted |
                    StreamModelTurnRetried |
                    StreamDone
  alias StreamItem = DriveItem | StreamError
end
