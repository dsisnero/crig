module Crig
  # Conversation validation and constructors for real or synthetic tool
  # results (upstream #2403).
  module Transcript
    def self.invalid_arguments_feedback(tool : String | Completion::ToolName, raw : String) : String
      "The arguments for tool `#{tool}` are not a JSON object: #{raw}. Call the tool again with a JSON object as its arguments."
    end

    # The result every other call of a turn gets when one call was retried or
    # skipped: none of the turn's calls ran.
    TOOL_NOT_EXECUTED_DUE_TO_INVALID_PEER =
      "Tool not executed because another tool call in the same assistant turn was invalid."

    # The tool results answering a turn with an invalid call, in call order:
    # `feedback` for the call `invalid`, `TOOL_NOT_EXECUTED_DUE_TO_INVALID_PEER`
    # for every other call. Empty when `content` has no tool calls.
    def self.invalid_call_feedback(content : Array(Completion::AssistantContent), invalid : Completion::CallId, feedback : String) : Array(Completion::UserContent)
      content.compact_map do |part|
        call = part.tool_call || next
        if call.id == invalid
          tool_result_message(call.id, call.function.name, feedback)
        else
          not_executed(call)
        end
      end
    end

    # The result of a call the run did not execute because a call beside it
    # was invalid.
    def self.not_executed(call : Completion::ToolCall) : Completion::UserContent
      tool_result_message(call.id, call.function.name, TOOL_NOT_EXECUTED_DUE_TO_INVALID_PEER)
    end

    # Whether a generated assistant turn is empty: every part is blank
    # (`AssistantContent#blank?`, the rule replay drops parts by). An empty
    # turn must not enter history.
    # ameba:disable Naming/PredicateName
    def self.is_empty_assistant_turn(content : Array(Completion::AssistantContent)) : Bool
      content.all?(&.blank?)
    end

    # The text parts of an assistant turn, concatenated.
    def self.assistant_text_from_choice(content : Array(Completion::AssistantContent)) : String
      String.build do |text|
        content.each { |part| text << (part.text.try(&.text) || "") }
      end
    end

    # Why a history is not a canonical transcript. See `validate_canonical`.
    class TranscriptError < Exception
      enum Kind
        ConsecutiveAssistant
        UnansweredToolCall
        OrphanToolResult
      end

      getter kind : Kind
      # Index of the offending message.
      getter index : Int32
      # The offending call id, when the failure names one.
      getter call_id : Completion::CallId?

      def initialize(@kind : Kind, @index : Int32, @call_id : Completion::CallId? = nil, message : String = "")
        super(message)
      end

      # Two assistant messages in a row (index of the second).
      def self.consecutive_assistant(index : Int) : self
        new(Kind::ConsecutiveAssistant, index, nil,
          "consecutive assistant messages at index #{index}")
      end

      # An assistant tool call whose result is not in the next message.
      def self.unanswered_tool_call(index : Int, call_id : Completion::CallId) : self
        new(Kind::UnansweredToolCall, index, call_id,
          "tool call `#{call_id}` at index #{index} has no result in the following message")
      end

      # A tool result that answers no call from the immediately preceding
      # assistant message.
      def self.orphan_tool_result(index : Int, call_id : Completion::CallId) : self
        new(Kind::OrphanToolResult, index, call_id,
          "tool result `#{call_id}` at index #{index} answers no call from the preceding assistant message")
      end
    end

    # Rejects consecutive assistant messages, unanswered tool-call ids, and
    # results without a pending call. Each pending id must be answered once in
    # the next user message, before another assistant message or the end of
    # history. System messages reset the consecutive-assistant check but retain
    # pending calls. Duplicate call ids are treated as one pending id.
    def self.validate_canonical(messages : Array(Completion::Message)) : Nil
      prev_assistant_calls : Set(Completion::CallId)? = nil
      prev_was_assistant = false

      messages.each_with_index do |message, index|
        case message.role
        in .assistant?
          raise TranscriptError.consecutive_assistant(index) if prev_was_assistant
          if pending = prev_assistant_calls
            prev_assistant_calls = nil
            if call_id = pending.first?
              raise TranscriptError.unanswered_tool_call(index - 1, call_id)
            end
          end
          calls = assistant_tool_call_ids(message)
          prev_assistant_calls = calls.empty? ? nil : calls
          prev_was_assistant = true
        in .user?
          pending = prev_assistant_calls || Set(Completion::CallId).new
          prev_assistant_calls = nil
          answer_tool_results(message, pending, index)
          if call_id = pending.first?
            raise TranscriptError.unanswered_tool_call(index > 0 ? index - 1 : 0, call_id)
          end
          prev_was_assistant = false
        in .system?
          prev_was_assistant = false
        end
      end

      if pending = prev_assistant_calls
        if call_id = pending.first?
          raise TranscriptError.unanswered_tool_call(messages.size > 0 ? messages.size - 1 : 0, call_id)
        end
      end
      nil
    end

    # The tool-call ids an assistant message carries.
    private def self.assistant_tool_call_ids(message : Completion::Message) : Set(Completion::CallId)
      ids = Set(Completion::CallId).new
      message.content.each do |item|
        next unless item.is_a?(Completion::AssistantContent)
        if call = item.tool_call
          ids << call.id
        end
      end
      ids
    end

    # Remove each tool result's call id from `pending`; an unknown id is an
    # orphan result.
    private def self.answer_tool_results(message : Completion::Message, pending : Set(Completion::CallId), index : Int) : Nil
      message.content.each do |item|
        next unless item.is_a?(Completion::UserContent)
        if result = item.tool_result
          id = result.call
          raise TranscriptError.orphan_tool_result(index, id) unless pending.delete(id)
        end
      end
    end

    # Shape a canonical real tool output as a tool result without reparsing text.
    def self.tool_result_output(call : Completion::CallId, name : String, output : Crig::Tool::ToolOutput) : Completion::UserContent
      Completion::UserContent.new(
        Completion::UserContent::Kind::ToolResult,
        tool_result: Completion::ToolResult.new(call, name, output.into_content.to_a),
      )
    end

    # Constructs a synthetic tool result containing verbatim text, such as
    # recovery feedback or a skip reason. JSON-shaped text is not reinterpreted.
    def self.tool_result_message(call : Completion::CallId, name : String | Completion::ToolName, message : String) : Completion::UserContent
      Completion::UserContent.new(
        Completion::UserContent::Kind::ToolResult,
        tool_result: Completion::ToolResult.new(call, name, [Completion::ToolResultContent.text(message)], error: true),
      )
    end
  end
end
