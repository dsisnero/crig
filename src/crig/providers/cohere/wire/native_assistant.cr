module Crig::Providers::Cohere::Wire
  # Native assistant encoding preserves replay items and points their citations.
  class NativeAssistant
    alias C = Crig::Completion
    @content = [] of JSON::Any
    @calls = [] of JSON::Any
    @citations = [] of JSON::Any
    @plan = ""

    def self.encode(turn : C::AssistantMessage, target : NativeReplayTarget, ids : Crig::Providers::Internal::WireIds) : JSON::Any?
      new.encode(turn, target, ids)
    end

    def encode(turn : C::AssistantMessage, target : NativeReplayTarget, ids : Crig::Providers::Internal::WireIds) : JSON::Any?
      turn.content.each { |block| append(block, target, ids) }
      return if @content.empty? && @calls.empty?
      fields = {"role" => JSON::Any.new("assistant")}
      fields["content"] = JSON::Any.new(@content) unless @content.empty?
      fields["tool_plan"] = JSON::Any.new(@plan) unless @plan.empty?
      fields["tool_calls"] = JSON::Any.new(@calls) unless @calls.empty?
      fields["citations"] = JSON::Any.new(@citations) unless @citations.empty?
      JSON::Any.new(fields)
    end

    private def append(block : C::AssistantContent, target : NativeReplayTarget, ids : Crig::Providers::Internal::WireIds) : Nil
      replay = block.replay(target, ids)
      kind = replay.item.try { |item| Crig::JSONUtils::Lenient.str(item, "type") } || replay.identity["type"]?.try(&.as_s?)
      item = replay.item.try(&.as_h?).try(&.dup) || {} of String => JSON::Any
      cited = item.delete("citations").try(&.as_a?) || [] of JSON::Any
      if call = block.tool_call
        append_call(call, ids, item)
      elsif opaque = block.opaque
        @content << opaque.item if opaque.replay? && opaque.item.as_h?.try(&.has_key?("type"))
      elsif part = canonical(block, kind, cited)
        cited.each do |citation|
          citation = citation.clone
          citation.as_h?.try { |fields| fields["content_index"] = JSON::Any.new(@content.size.to_i64) }
          @citations << citation
        end
        @content << (item.empty? ? part : JSON::Any.new(item))
      end
    end

    private def canonical(block : C::AssistantContent, kind : String?, cited : Array(JSON::Any)) : JSON::Any?
      if reasoning = block.reasoning
        text = reasoning.text
        if kind == "tool_plan"
          @plan += text
          @citations.concat(cited)
          return
        end
        return if text.empty?
        return JSON.parse({"type" => "thinking", "thinking" => text}.to_json)
      end
      text = block.text.try(&.text) || ""
      return if text.empty?
      JSON.parse({"type" => "text", "text" => text}.to_json)
    end

    private def append_call(call : C::ToolCall, ids : Crig::Providers::Internal::WireIds, item : Hash(String, JSON::Any)) : Nil
      item["type"] ||= JSON::Any.new("function")
      item["id"] = JSON::Any.new(ids.spell(call.id))
      function = item["function"]?.try(&.as_h?).try(&.dup) || {} of String => JSON::Any
      function["name"] = JSON::Any.new(call.function.name.to_s)
      function["arguments"] = JSON::Any.new(call.function.arguments_value.to_json)
      item["function"] = JSON::Any.new(function)
      @calls << JSON::Any.new(item)
    end
  end
end
