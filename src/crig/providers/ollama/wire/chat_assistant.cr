module Crig::Providers::Ollama::Wire
  # One prepared assistant turn as native content, thinking and whole calls.
  module ChatAssistant
    alias C = Crig::Completion

    def self.encode(turn : C::AssistantMessage, target : ChatTarget, ids : Crig::Providers::Internal::WireIds) : JSON::Any?
      text = ""
      thinking = [] of String
      calls = [] of JSON::Any
      turn.content.each do |block|
        if part = block.text
          text += part.text
        elsif reasoning = block.reasoning
          thinking << reasoning.text unless reasoning.text.empty?
        elsif call = block.tool_call
          calls << call_item(call, block.replay(target, ids), ids)
        end
      end
      return if text.empty? && thinking.empty? && calls.empty?
      message = {"role" => JSON::Any.new("assistant"), "content" => JSON::Any.new(text)}
      message["thinking"] = JSON::Any.new(thinking.join('\n')) unless thinking.empty?
      message["tool_calls"] = JSON::Any.new(calls) unless calls.empty?
      JSON::Any.new(message)
    end

    private def self.call_item(call : C::ToolCall, replay : C::History::Replay, ids : Crig::Providers::Internal::WireIds) : JSON::Any
      item = replay.item.try(&.as_h?).try(&.dup) || replay.identity.dup
      item["id"] = JSON::Any.new(ids.spell(call.id))
      function = item["function"]?.try(&.as_h?).try(&.dup) || {} of String => JSON::Any
      function["name"] = JSON::Any.new(call.function.name.to_s)
      function["arguments"] = call.function.arguments_value
      item["function"] = JSON::Any.new(function)
      JSON::Any.new(item)
    end
  end
end
