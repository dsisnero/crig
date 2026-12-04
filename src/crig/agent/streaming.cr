require "./stream_unknown"
require "./stream_completion_call"

module Crig
  struct StreamTextDelta
    getter delta : String
    getter aggregated : String

    def initialize(@delta : String, @aggregated : String = "")
    end
  end

  # One reasoning fragment as the reply streamed it (upstream
  # `StreamEvent::Reasoning`). `aggregated` is the text accumulated for the
  # same reasoning part through this fragment, and `reasoning_id` names that
  # part for the whole reply.
  struct StreamReasoningDelta
    getter delta : String
    getter aggregated : String
    getter reasoning_id : String

    def initialize(@delta : String, @aggregated : String = "", @reasoning_id : String = "")
    end
  end

  # One argument fragment of a named allowed call (StreamEvent::Arguments).
  # Canonical model streams without fragments state the whole arguments once.
  struct StreamToolCallDelta
    getter tool_call_id : String
    getter tool_name : String
    getter arguments : String
    getter provider_call_id : String?

    def initialize(@tool_call_id : String, @tool_name : String, @arguments : String, @provider_call_id : String? = nil)
    end
  end

  # The validated call the model emitted, once its part ends (upstream
  # `StreamEvent::End` and the turn's `ToolCall` item).
  struct StreamToolCall
    getter call : Completion::ToolCall

    def initialize(@call : Completion::ToolCall)
    end
  end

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
  # `MultiTurnStreamItem::ModelTurnRetried`): deltas emitted for it were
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

  alias DriveItem = StreamCompletionCall | StreamUnknown | StreamTextDelta | StreamReasoningDelta | StreamToolCallDelta | StreamToolCall | StreamToolResult | StreamToolCalls | StreamToolExecutionCommitted | StreamModelTurnRetried | StreamDone
  alias StreamItem = DriveItem | StreamError
end
