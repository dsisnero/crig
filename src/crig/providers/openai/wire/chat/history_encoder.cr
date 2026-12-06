require "./user_encoder"

module Crig::Providers::OpenAI::Wire::Chat
  # Rebuild prepared OpenAI Chat history; provider items leave only via replay.
  class HistoryEncoder
    alias C = Crig::Completion
    alias Message = Crig::Providers::OpenAI::Chat::Message

    def initialize(@target : ReplayTarget)
    end

    def messages(request : C::Request::CompletionRequest, *, ignore_raw_tools : Bool = false, encoded_model : String? = nil) : JSON::Any
      model = encoded_model || request.model || @target.model
      ids = Crig::Providers::Internal::WireIds.for_target(request.chat_history, @target, model)
      raw_tools = ignore_raw_tools ? [] of JSON::Any : C::History.raw_tools(request)
      custom = raw_tools.compact_map do |tool|
        tool["custom"]?.try(&.as_h?).try(&.["name"]?).try(&.as_s?) if tool["type"]?.try(&.as_s?) == "custom"
      end
      result = [] of JSON::Any
      request.chat_history.each do |message|
        if message.role.system?
          result << JSON::Any.new({"role" => JSON::Any.new("system"), "content" => JSON::Any.new([JSON::Any.new({"type" => JSON::Any.new("text"), "text" => JSON::Any.new(message.rag_text || "")})])})
        elsif message.role.assistant?
          if encoded = assistant(message.content.map(&.as(C::AssistantContent)), ids, custom, model)
            result << encoded
          end
        else
          pending = [] of C::UserContent
          message.content.each do |part|
            content = part.as(C::UserContent)
            if content.tool_result
              flush_user(result, pending, ids)
              converted = UserEncoder.messages([content], ids, @target.result_parts?(model), @target.accepts(model).tool_result_images?)
              converted.each { |entry| result << entry.to_json_value }
            else
              pending << content
            end
          end
          flush_user(result, pending, ids)
        end
      end
      raise Crig::EncodeError.request("OpenAI Chat Completions request has no provider-compatible messages after conversion") if result.empty?
      JSON::Any.new(result)
    end

    private def flush_user(messages : Array(JSON::Any), pending : Array(C::UserContent), ids : Crig::Providers::Internal::WireIds) : Nil
      return if pending.empty?
      # The native user-part contract includes linked PDFs on fetching dialects;
      # the adapter has already applied the target's encodes/media policy.
      UserEncoder.messages(pending, ids, allow_linked_pdfs: true).each { |entry| messages << entry.to_json_value }
      pending.clear
    end

    private def assistant(blocks : Array(C::AssistantContent), ids : Crig::Providers::Internal::WireIds, custom : Array(String), model : String) : JSON::Any?
      text = String::Builder.new
      parts = [] of JSON::Any
      calls = [] of JSON::Any
      fields = {} of String => JSON::Any
      reasoning = {} of String => String
      has_parts = false
      blocks.each do |block|
        replay = block.replay(@target, ids)
        item = replay.item.try(&.as_h?)
        case block.kind
        in .text?
          value = block.text.try(&.text) || ""
          text << value
          parts << JSON::Any.new({"type" => JSON::Any.new("text"), "text" => JSON::Any.new(value)})
          fields.merge!(item) if item && replay.kind.item?
        in .reasoning?
          has_parts = append_reasoning(block, replay, item, fields, reasoning, parts, model) || has_parts
        in .tool_call?
          call = block.tool_call || next
          calls << call_item(call, item || replay.identity, ids, custom)
        in .opaque?
          if opaque = block.opaque
            if opaque.replay? && opaque.item.as_h?.try(&.has_key?("type"))
              has_parts = true
              parts << opaque.item
            end
          end
        in .image?
        end
      end
      assistant_message(text.to_s, parts, calls, fields, reasoning, has_parts, model)
    end

    private def append_reasoning(block : C::AssistantContent, replay : C::History::Replay, item : Hash(String, JSON::Any)?, fields : Hash(String, JSON::Any), reasoning : Hash(String, String), parts : Array(JSON::Any), model : String) : Bool
      if item && item.has_key?("type")
        parts << JSON::Any.new(item)
        return true
      end
      if replay.kind.identity? && replay.identity["type"]?.try(&.as_s?) == "thinking"
        parts << JSON::Any.new({"type" => JSON::Any.new("thinking"), "thinking" => JSON::Any.new([JSON::Any.new({"type" => JSON::Any.new("text"), "text" => JSON::Any.new(block.reasoning.try(&.text) || "")})])})
        return true
      end
      field = reasoning_field(replay, item, fields, model)
      if field
        value = block.reasoning.try(&.text) || ""
        reasoning[field] = reasoning.has_key?(field) ? "#{reasoning[field]}\n#{value}" : value
      end
      false
    end

    private def reasoning_field(replay : C::History::Replay, item : Hash(String, JSON::Any)?, fields : Hash(String, JSON::Any), model : String) : String?
      return replay.identity.keys.first? if replay.kind.identity?
      return @target.reasoning_field(model) unless item
      field = nil
      item.each do |key, value|
        if value.as_s?
          field ||= key
        else
          previous = fields[key]?.try(&.as_a?)
          more = value.as_a?
          fields[key] = previous && more ? JSON::Any.new(previous + more) : value
        end
      end
      field
    end

    private def assistant_message(text : String, parts : Array(JSON::Any), calls : Array(JSON::Any), fields : Hash(String, JSON::Any), reasoning : Hash(String, String), has_parts : Bool, model : String) : JSON::Any?
      message = {"role" => JSON::Any.new("assistant")}
      if has_parts
        message["content"] = JSON::Any.new(parts)
      elsif !text.empty?
        message["content"] = JSON::Any.new(text)
      end
      reasoning.each { |key, thought| message[key] = JSON::Any.new(thought) }
      message.merge!(fields)
      message["tool_calls"] = JSON::Any.new(calls) unless calls.empty?
      return if !message.has_key?("content") && !message.has_key?("audio") && calls.empty?
      if field = @target.reasoning_field(model)
        message[field] ||= JSON::Any.new("")
      end
      JSON::Any.new(message)
    end

    private def call_item(call : C::ToolCall, native : Hash(String, JSON::Any), ids : Crig::Providers::Internal::WireIds, custom : Array(String)) : JSON::Any
      item = native.dup
      kind = item["type"]?.try(&.as_s?) || (custom.includes?(call.function.name.to_s) ? "custom" : "function")
      item["type"] = JSON::Any.new(kind)
      item["id"] = JSON::Any.new(ids.spell(call.id))
      slot = kind == "custom" ? "custom" : "function"
      fields = item[slot]?.try(&.as_h?).try(&.dup) || {} of String => JSON::Any
      fields["name"] = JSON::Any.new(call.function.name.to_s)
      value = if kind == "custom"
                input = call.function.arguments["input"]?
                input.try(&.as_s?) || input.try(&.to_json) || ""
              else
                call.function.arguments.to_json
              end
      fields[kind == "custom" ? "input" : "arguments"] = JSON::Any.new(value)
      item[slot] = JSON::Any.new(fields)
      JSON::Any.new(item)
    end
  end
end
