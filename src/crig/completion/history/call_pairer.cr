module Crig::Completion::History
  # The second pass: calls have exactly one result, held systems follow those
  # results, and skipped turns leave no orphan results behind.
  class CallPairer
    @shaped = [] of Message
    @waiting = [] of ToolCall
    @held = [] of Message
    @pending = [] of UserContent
    @pending_gap = false
    @gap = false

    def initialize(@stored : Bool, @answers : Bool)
    end

    def adapt(history : Array(Message?)) : Array(Message)
      merged = [] of Message?
      history.each do |message|
        previous = merged.last?
        if previous && message && previous.role.user? && message.role.user? && !previous.content.empty? && !message.content.empty?
          merged[-1] = Message.new(Message::Role::User, previous.content + message.content)
        else
          merged << message
        end
      end
      merged.each do |message|
        unless message
          close
          @stored = false
          @gap = true
          next
        end
        case message.role
        in .assistant?
          close
          @stored = false
          if message.stop.try(&.failure?)
            @gap = true
            next
          end
          @gap = false
          @waiting = message.content.compact_map { |part| part.as(AssistantContent).tool_call }.uniq! { |call| {call.local?, call.id} }
          @shaped << message
        in .user?
          user(message.content.map(&.as(UserContent)))
        in .system?
          if @waiting.empty?
            @gap = false
            @shaped << message
          else
            @held << message
          end
        end
      end
      close
      @shaped
    end

    private def user(content : Array(UserContent)) : Nil
      if content.empty?
        close
        @shaped << Message.user(content)
        @gap = false
        return
      end
      answered = @pending.compact_map { |part| part.tool_result.try { |result| {result.local?, result.call} } }.to_set
      content = content.select do |part|
        if result = part.tool_result
          (@stored || @waiting.any? { |call| call.id == result.call && call.local? == result.local? }) && !!answered.add?({result.local?, result.call})
        else
          true
        end
      end
      return if content.empty? && @waiting.empty?
      only_results = !content.empty? && content.all?(&.kind.tool_result?)
      @pending_gap = @gap if @pending.empty?
      @pending.concat(content)
      @gap = false
      return if only_results && @waiting.any? { |call| !answered.includes?({call.local?, call.id}) }
      close
    end

    private def close : Nil
      content = @pending
      @pending = [] of UserContent
      @waiting.clear unless @answers
      @waiting.each do |call|
        unless content.any? { |part| part.tool_result.try { |result| result.call == call.id && result.local? == call.local? } }
          content << UserContent.new(UserContent::Kind::ToolResult, tool_result: call.error_result([ToolResultContent.text(NO_RESULT_PROVIDED)]))
        end
      end
      @waiting.clear
      content = content.select(&.kind.tool_result?) + content.reject(&.kind.tool_result?)
      text = [] of UserContent
      unless @held.empty?
        index = content.index { |part| !part.kind.tool_result? } || content.size
        text = content[index..]
        content = content[0...index]
      end
      unless content.empty?
        previous = @shaped.last?
        if @pending_gap && previous && previous.role.user?
          @shaped[-1] = Message.new(Message::Role::User, previous.content + content.map(&.as(UserContent | AssistantContent)))
        else
          @shaped << Message.user(content)
        end
      end
      @shaped.concat(@held)
      @held.clear
      @shaped << Message.user(text) unless text.empty?
      @pending_gap = false
    end
  end
end
