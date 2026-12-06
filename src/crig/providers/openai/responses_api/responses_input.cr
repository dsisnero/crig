module Crig::Providers::OpenAI
  # Native Responses input (pinned responses_api/mod.rs::input). Prepared
  # history owns eligibility; each block's replay door owns item vs identity.
  class ResponsesInput
    alias C = Crig::Completion
    alias H = C::History
    @custom : Set(String)

    alias Ids = Crig::Providers::Internal::WireIds

    def initialize(@target : ResponsesReplayTarget, tools : Array(ResponsesToolDefinition), @stateless : Bool)
      @custom = tools.select { |tool| tool.kind == "custom" }.map(&.name).to_set
      @calls = {} of String => Bool
    end

    def items(history : Array(C::Message), model : String) : Array(JSON::Any)
      ids = Ids.for_target(history, @target, model)
      items = [] of JSON::Any
      history.each_with_index do |message, position|
        case message.role
        in .system?
          items << message_item("system", text_part(message.rag_text || ""))
        in .user?
          message.content.each { |part| user(items, part.as(C::UserContent), ids) }
        in .assistant?
          items.concat(assistant(message.content.map(&.as(C::AssistantContent)), ids, position))
        end
      end
      items
    end

    private def user(items : Array(JSON::Any), part : C::UserContent, ids : Ids) : Nil
      if result = part.tool_result
        call_id = ids.spell(result.call)
        custom = @calls.fetch(call_id) { @custom.includes?(result.name) }
        fields = {"type" => JSON::Any.new(custom ? "custom_tool_call_output" : "function_call_output"), "call_id" => JSON::Any.new(call_id), "output" => result_output(result.content)}
        fields["status"] = JSON::Any.new("completed") unless custom
        items << JSON::Any.new(fields)
        return
      end
      content = case part.kind
                in .text?
                  text = part.text.try(&.text) || ""
                  return if text.strip.empty?
                  text_part(text)
                in .image?
                  ResponsesMedia.image(part.image || raise unsendable("image")) || raise unsendable("image")
                in .document?
                  ResponsesMedia.document(part.document || raise unsendable("document")) || raise unsendable("document")
                in .audio?, .video?, .tool_result?
                  raise unsendable(part.kind.to_s.downcase)
                end
      items << message_item("user", content)
    end

    private def result_output(content : Array(C::ToolResultContent)) : JSON::Any
      parts = content.map do |part|
        case part.kind
        in .text?  then text_part(part.text.try(&.text) || "")
        in .json?  then text_part(part.json_value.try(&.to_json) || "null")
        in .image? then ResponsesMedia.image(part.image || raise unsendable("tool-result image")) || raise unsendable("tool-result image")
        end
      end
      if parts.size == 1 && parts[0]["type"].as_s == "input_text"
        parts[0]["text"]
      else
        JSON::Any.new(parts)
      end
    end

    private def assistant(blocks : Array(C::AssistantContent), ids : Ids, position : Int32) : Array(JSON::Any)
      items = [] of JSON::Any
      texts = 0
      unpaired = false
      blocks.each do |block|
        replay = block.replay(@target, ids)
        if unpaired && !block.kind.reasoning?
          unpaired = false
          replay = H::Replay.new(H::Replay::Kind::Rebuild)
        end
        if unresolvable?(block, replay)
          unpaired = true
          next
        end
        if replay.kind.item? && (item = replay.item)
          remember_call(item)
          items << item
          next
        end
        if block.kind.text?
          items << text_item(block, replay.identity, position, texts)
          texts += 1
        else
          if item = canonical_item(block, replay.identity, ids)
            items << item
          end
        end
      end
      items
    end

    private def text_item(block : C::AssistantContent, identity : Hash(String, JSON::Any), position : Int32, texts : Int32) : JSON::Any
      synthetic = texts == 0 ? "msg_rig_#{position}" : "msg_rig_#{position}_#{texts}"
      fields = {"type" => JSON::Any.new("message"), "role" => JSON::Any.new("assistant"), "status" => JSON::Any.new("completed"), "id" => JSON::Any.new(item_id(identity) || synthetic), "content" => JSON::Any.new([JSON::Any.new({"type" => JSON::Any.new("output_text"), "text" => JSON::Any.new(block.text.try(&.text) || ""), "annotations" => JSON::Any.new([] of JSON::Any)})])}
      if phase = identity["phase"]?.try(&.as_s?)
        fields["phase"] = JSON::Any.new(phase)
      end
      JSON::Any.new(fields)
    end

    private def canonical_item(block : C::AssistantContent, identity : Hash(String, JSON::Any), ids : Ids) : JSON::Any?
      case block.kind
      in .text?
        nil
      in .tool_call?
        call = block.tool_call || raise unsendable("call")
        call_item(call, identity, ids)
      in .reasoning?
        reasoning_item(block, identity)
      in .opaque?
        opaque = block.opaque
        opaque.item if opaque && opaque.replay?
      in .image?
        raise unsendable("assistant image")
      end
    end

    private def unresolvable?(block : C::AssistantContent, replay : H::Replay) : Bool
      return false unless @stateless && block.kind.reasoning?
      return false if replay.kind.rebuild?
      fields = replay.item.try(&.as_h?) || replay.identity
      fields["encrypted_content"]?.try(&.as_s?).try(&.empty?) != false
    end

    private def remember_call(item : JSON::Any) : Nil
      kind = item["type"]?.try(&.as_s?)
      return unless kind == "function_call" || kind == "custom_tool_call"
      if call_id = item["call_id"]?.try(&.as_s?)
        @calls[call_id] = kind == "custom_tool_call"
      end
    end

    private def call_item(call : C::ToolCall, identity : Hash(String, JSON::Any), ids : Ids) : JSON::Any
      call_id = ids.spell(call.id)
      kind = identity["type"]?.try(&.as_s?)
      custom = kind == "custom_tool_call" || (kind.nil? && @custom.includes?(call.function.name.to_s))
      @calls[call_id] = custom
      arguments = call.function.arguments.to_json
      payload = custom ? (call.function.arguments["input"]?.try(&.as_s?) || arguments) : arguments
      fields = {"type" => JSON::Any.new(custom ? "custom_tool_call" : "function_call"), "call_id" => JSON::Any.new(call_id), "name" => JSON::Any.new(call.function.name.to_s), (custom ? "input" : "arguments") => JSON::Any.new(payload)}
      if id = item_id(identity, custom ? "ctc_" : "fc_")
        fields["id"] = JSON::Any.new(id)
      end
      JSON::Any.new(fields)
    end

    private def reasoning_item(block : C::AssistantContent, identity : Hash(String, JSON::Any)) : JSON::Any?
      id = item_id(identity) || return
      text = block.reasoning.try(&.text) || ""
      summary = text.empty? ? [] of JSON::Any : [JSON::Any.new({"type" => JSON::Any.new("summary_text"), "text" => JSON::Any.new(text)})]
      fields = {"type" => JSON::Any.new("reasoning"), "id" => JSON::Any.new(id), "summary" => JSON::Any.new(summary)}
      if ciphertext = identity["encrypted_content"]?
        fields["encrypted_content"] = ciphertext
      end
      JSON::Any.new(fields)
    end

    private def item_id(identity : Hash(String, JSON::Any), prefix : String = "") : String?
      id = identity["id"]?.try(&.as_s?) || return
      id if !id.empty? && id.starts_with?(prefix) && id.bytesize <= 64
    end

    private def text_part(text : String) : JSON::Any
      JSON::Any.new({"type" => JSON::Any.new("input_text"), "text" => JSON::Any.new(text)})
    end

    private def message_item(role : String, part : JSON::Any) : JSON::Any
      JSON::Any.new({"type" => JSON::Any.new("message"), "role" => JSON::Any.new(role), "content" => JSON::Any.new([part])})
    end

    private def unsendable(part : String) : Crig::EncodeError
      Crig::EncodeError.request("the Responses API cannot carry this #{part}; prepare the request first")
    end
  end
end
