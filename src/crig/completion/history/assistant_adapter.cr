module Crig::Completion::History
  class AssistantAdapter
    def initialize(@target : ReplayTarget, @model : String, @context : Fingerprint?, @accepts : Accepts, @ids : Renamed)
    end

    def same?(origin : Origin?) : Bool
      return false unless origin
      origin.same_model?(@target.api, @target.provider, @model) && (@context.nil? || origin.context == @context)
    end

    def hosted_pairs(history : Array(Message)) : Set({Int32, Int32})
      open = {} of String => {Int32, Int32}
      paired = Set({Int32, Int32}).new
      history.each_with_index do |message, position|
        next if !message.role.assistant? || message.stop.try(&.failure?) || !same?(message.origin)
        message.content.each_with_index do |part, index|
          opaque = part.as(AssistantContent).opaque
          next unless opaque && opaque.replay?
          next unless pair = @target.hosted_pair(opaque.item)
          side, id = pair
          if side.use?
            open[id] = {position, index}
          elsif used = open.delete(id)
            paired << used << {position, index}
          end
        end
      end
      paired
    end

    def adapt(turn : AssistantMessage, hosted : Set(Int32), last : Bool) : AssistantMessage
      return turn if turn.stop.try(&.failure?)
      same = same?(turn.origin)
      @ids.turn
      content = turn.content.map do |original|
        block = shape(original, turn.origin, same)
        next unless block
        if opaque = block.opaque
          next if !@accepts.tools? && @target.hosted_needs_tools? && @target.hosted_pair(opaque.item)
        end
        block.blank? ? nil : block
      end
      kept = same ? paired(content, hosted, last) : content.compact
      AssistantMessage.new(kept, turn.origin, turn.stop)
    end

    private def shape(block : AssistantContent, origin : Origin?, same : Bool) : AssistantContent?
      same ? same_block(block) : foreign_block(block, origin)
    end

    private def same_block(block : AssistantContent) : AssistantContent?
      if call = block.tool_call
        item = @target.call_id_slot ? block.native_item : nil
        renamed = call.with_id(@ids.claim(call, call.id))
        result = AssistantContent.new(AssistantContent::Kind::ToolCall, tool_call: renamed)
        return result.canonical.with_native(item) if item && result.native_item.nil?
        return result
      end
      return if block.kind.image? && !@accepts.assistant_images?
      block
    end

    private def foreign_block(block : AssistantContent, origin : Origin?) : AssistantContent?
      canonical = block.canonical
      case canonical.kind
      in .reasoning?
        reasoning = canonical.reasoning || return
        return if reasoning.redacted? || reasoning.text.strip.empty?
        AssistantContent.text(reasoning.text)
      in .opaque?
        nil
      in .image?
        return AssistantContent.text(ASSISTANT_IMAGE_OMITTED) unless @accepts.assistant_images?
        image = canonical.image || return
        AssistantContent.new(AssistantContent::Kind::Image, image: Image.new(image.data, image.media_type, image.detail))
      in .text?
        AssistantContent.text(canonical.text.try(&.text) || "")
      in .tool_call?
        call = canonical.tool_call || return
        id = @ids.claim(call, @target.normalize_tool_call_id(call.id, @model, origin))
        call = ToolCall.new(id, call.function, local: call.local? || @ids.issued?(id))
        AssistantContent.new(AssistantContent::Kind::ToolCall, tool_call: call)
      end
    end

    private def provider_item(block : AssistantContent) : JSON::Any?
      if opaque = block.opaque
        return opaque.item if opaque.replay?
      end
      block.native_item || block.stale_item.try { |item| @target.identity(item).empty? ? nil : item }
    end

    private def paired(content : Array(AssistantContent?), hosted : Set(Int32), last : Bool) : Array(AssistantContent)
      content.each_with_index do |block, position|
        opaque = block.try(&.opaque)
        next unless opaque && opaque.replay?
        next unless pair = @target.hosted_pair(opaque.item)
        running = last && pair[0].use? && content[(position + 1)..].compact.all? { |following| following.kind.tool_call? || following.kind.opaque? }
        content[position] = nil unless hosted.includes?(position) || running
      end
      dependent(content)
    end

    private def dependent(content : Array(AssistantContent?)) : Array(AssistantContent)
      (content.size - 1).downto(0) do |position|
        block = content[position] || next
        item = provider_item(block) || next
        next unless @target.needs_next?(item)
        following = content[position + 1]?
        gone = if following
                 if opaque = following.opaque
                   !opaque.replay?
                 elsif following.kind.tool_call? && !@accepts.tools?
                   true
                 else
                   provider_item(following).nil?
                 end
               else
                 true
               end
        content[position] = nil if gone
      end
      content.compact
    end
  end
end
