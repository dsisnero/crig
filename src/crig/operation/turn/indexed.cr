require "../indexed_draft"

module Crig::Operation
  # High-range indices assigned to items whose provider gives none.
  AUTO_INDEX = 1_u64 << 30

  # Indexed writer state shares the fold and event positions with legacy writers.
  # The old slot API retires with its decoder consumers (plans/v44.md P6/P7).
  class Turn
    @indexed_open = {} of UInt64 => IndexedDraft
    @indexed_ended = {} of UInt64 => Int32
    @indexed_positions : Hash(Int32, UInt64)? = nil
    @indexed_lead : Int32? = nil
    @indexed_next : UInt64 = AUTO_INDEX
    @indexed_run : UInt64? = nil
    @indexed_last_call : UInt64? = nil
    @indexed_ids = Set({Bool, String}).new
    @indexed_first_incomplete : Int32? = nil
    @indexed_unfinished_call = false
    property call_id_slot : String? = nil

    def fresh_index : UInt64
      index = @indexed_next
      @indexed_next += 1
      index
    end

    def order_by_index : Nil
      @indexed_positions ||= {} of Int32 => UInt64
    end

    def lead(index : UInt64) : Nil
      @indexed_lead ||= indexed_draft(index).part.index
    end

    def open_item(items : Items, index : UInt64, block : Block, item : JSON::Any) : Nil
      raise Crig::ProviderError.response("the reply opened item #{index} twice") if @indexed_open.has_key?(index)
      draft = IndexedDraft.new(next_part, block, item)
      @indexed_positions.try { |positions| positions[draft.part.index] = index }
      @indexed_ended.delete(index)
      @indexed_open[index] = draft
      indexed_stream_call(items, draft) if block.kind.call?
    end

    def push_item(items : Items, index : UInt64, fragment : String) : Nil
      return if fragment.empty?
      draft = indexed_draft(index)
      case draft.block.kind
      in .text?, .reasoning?
        draft.text += fragment
        indexed_start(items, draft)
        event = draft.block.kind.text? ? Crig::Streaming::StreamEvent.text(draft.part, fragment) : Crig::Streaming::StreamEvent.reasoning(draft.part, fragment)
        emit(items, event)
      in .call?
        draft.arguments.push(fragment)
        indexed_stream_call(items, draft)
      in .image?
        image = draft.image || raise Crig::ProviderError.response("missing image")
        unless image.data.kind.base64?
          raise Crig::ProviderError.response("the reply wrote data to the image item #{index}, which holds no base64 data")
        end
        draft.image = Crig::Completion::Image.base64((image.data.string_value || "") + fragment, image.media_type, image.detail, image.additional_params)
      in .opaque?
        raise Crig::ProviderError.response("the reply wrote text to the opaque item #{index}")
      end
    end

    def restate_item(index : UInt64, text : String) : Nil
      draft = indexed_draft(index)
      case draft.block.kind
      in .text?, .reasoning? then draft.text = text
      in .call?
        draft.arguments.restate(text)
        draft.streamed = draft.started? ? text.bytesize : 0
      in .image?, .opaque?
      end
    end

    def edit_item(items : Items, index : UInt64, &edit : JSON::Any -> JSON::Any) : Nil
      if draft = @indexed_open[index]?
        draft.item = edit.call(draft.item)
        return
      end
      position = @indexed_ended[index]? || raise indexed_not_open(index)
      items.each_with_index do |item, offset|
        event = item.event
        next unless event && event.event.end? && event.part.index == position
        if content = event.content
          items[offset] = Crig::Streaming::Item(Crig::Streaming::StreamEvent).event(Crig::Streaming::StreamEvent.ended(event.part, indexed_edit_content(content, &edit)))
        end
        return
      end
      if content = @choice[position]?
        @choice[position] = indexed_edit_content(content, &edit)
      end
    end

    def close_item(items : Items, index : UInt64, complete : Bool) : Nil
      draft = @indexed_open.delete(index) || raise indexed_not_open(index)
      indexed_stream_call(items, draft) if draft.block.kind.call?
      @indexed_run = nil if @indexed_run == index
      @indexed_ended[index] = draft.part.index
      unless complete || draft.block.kind.opaque?
        @indexed_first_incomplete = {@indexed_first_incomplete || draft.part.index, draft.part.index}.min
      end
      content = indexed_content(draft, complete)
      return unless content
      indexed_start(items, draft) unless draft.started?
      if call = content.tool_call
        if draft.streamed == 0
          emit(items, Crig::Streaming::StreamEvent.arguments(draft.part, call.function.arguments_value.to_json))
        end
      end
      emit(items, Crig::Streaming::StreamEvent.ended(draft.part, content))
    end

    def finish_items(items : Items, complete : Bool) : Nil
      @indexed_open.keys.sort_by! { |index| @indexed_open[index].part.index }.each do |index|
        draft = @indexed_open[index]
        @indexed_unfinished_call = true if !complete && draft.block.kind.call?
        close_item(items, index, complete || @indexed_run == index)
      end
    end

    def run_item(items : Items, block : Block, fragment : String) : UInt64
      current = @indexed_run
      if current
        held = @indexed_open[current]?
        same = held && ((held.block.kind.text? && block.kind.text?) || (held.block.kind.reasoning? && block.kind.reasoning? && !held.block.redacted? && !block.redacted?))
        current = nil unless same
      end
      unless current
        end_run(items)
        current = fresh_index
        open_item(items, current, block, JSON::Any.new(nil))
        @indexed_run = current
      end
      push_item(items, current, fragment)
      current
    end

    def end_run(items : Items) : Nil
      if index = @indexed_run
        close_item(items, index, true)
      end
    end

    def announce_item(index : UInt64, arguments : JSON::Any) : Nil
      draft = indexed_draft(index)
      draft.arguments.announced = arguments if draft.block.kind.call?
    end

    def fragment_item(items : Items, index : UInt64?, fragment : CallFragment) : Nil
      index = indexed_call_index(items, index, fragment)
      @indexed_last_call = index
      open_item(items, index, Block.pending_call, JSON::Any.new(nil)) unless @indexed_open.has_key?(index)
      draft = indexed_draft(index)
      unless draft.block.kind.call?
        raise Crig::ProviderError.response("the reply sent a call fragment for item #{index}, which is not a call")
      end
      if indexed_stated?(fragment.id)
        draft.id = fragment.id
        draft.local = false
      end
      draft.name = fragment.name || "" if draft.name.empty? && fragment.name.try { |name| !name.empty? }
      draft.arguments.push(fragment.arguments || "") if fragment.arguments
      indexed_stream_call(items, draft)
    end

    # Publish one already assembled block without discarding its native value.
    def write_content(items : Items, content : Crig::Completion::AssistantContent) : Nil
      if call = content.tool_call
        if @indexed_ids.includes?({call.local?, call.id})
          call = Crig::Completion::ToolCall.new("", call.function, call.signature, call.additional_params)
          content = Crig::Completion::AssistantContent.new(Crig::Completion::AssistantContent::Kind::ToolCall, tool_call: call)
        end
        @indexed_ids << {call.local?, call.id}
      end
      part = next_part
      kind = case content.kind
             in .text?      then Crig::Streaming::PartKind::Text
             in .reasoning? then Crig::Streaming::PartKind::Reasoning
             in .tool_call? then Crig::Streaming::PartKind::ToolCall
             in .image?     then Crig::Streaming::PartKind::Image
             in .opaque?    then Crig::Streaming::PartKind::Opaque
             end
      emit(items, Crig::Streaming::StreamEvent.start(part, kind, content.tool_call.try(&.function.name)))
      if text = content.text
        emit(items, Crig::Streaming::StreamEvent.text(part, text.text)) unless text.text.empty?
      elsif reasoning = content.reasoning
        emit(items, Crig::Streaming::StreamEvent.reasoning(part, reasoning.text)) unless reasoning.text.empty?
      elsif call = content.tool_call
        emit(items, Crig::Streaming::StreamEvent.arguments(part, call.function.arguments_value.to_json))
      end
      emit(items, Crig::Streaming::StreamEvent.ended(part, content))
    end

    private def indexed_call_index(items : Items, index : UInt64?, fragment : CallFragment) : UInt64
      id = indexed_stated?(fragment.id) ? fragment.id : nil
      if index
        indexed_reuse_call(items, index, id, fragment.name)
        return index
      end
      if id
        owner = @indexed_open.keys.sort!.find { |key| @indexed_open[key].block.kind.call? && @indexed_open[key].id == id }
        return owner if owner
      elsif last = @indexed_last_call
        held = @indexed_open[last]?
        return last if held && held.block.kind.call? && !held.arguments.complete?
      end
      fresh_index
    end

    private def indexed_reuse_call(items : Items, index : UInt64, id : String?, name : String?) : Nil
      held = @indexed_open[index]?
      return unless held && held.block.kind.call? && held.id && id && held.id != id
      complete = held.arguments.complete?
      return unless complete || name.try { |value| !value.empty? }
      moved = fresh_index
      @indexed_open[moved] = @indexed_open.delete(index) || raise indexed_not_open(index)
      close_item(items, moved, complete)
    end

    private def indexed_content(draft : IndexedDraft, complete : Bool) : Crig::Completion::AssistantContent?
      item = complete ? draft.item : JSON::Any.new(nil)
      content = case draft.block.kind
                in .text?
                  return if draft.text.empty? && item.raw.nil?
                  text = Crig::Completion::Text.new(draft.text).attach_citations([] of Crig::Completion::Citation, draft.citations)
                  Crig::Completion::AssistantContent.new(Crig::Completion::AssistantContent::Kind::Text, text: text)
                in .reasoning?
                  return if draft.text.empty? && !draft.block.redacted? && item.raw.nil?
                  Crig::Completion::AssistantContent.new(Crig::Completion::AssistantContent::Kind::Reasoning, reasoning: indexed_reasoning(draft))
                in .image?
                  Crig::Completion::AssistantContent.new(Crig::Completion::AssistantContent::Kind::Image, image: draft.image || raise Crig::ProviderError.response("missing image"))
                in .opaque?
                  return Crig::Completion::AssistantContent.opaque(Crig::Completion::Opaque.new(draft.item, complete && draft.block.replay?))
                in .call?
                  return indexed_call_content(draft, item)
                end
      item.raw.nil? ? content : content.with_native(item)
    end

    private def indexed_reasoning(draft : IndexedDraft) : Crig::Completion::Reasoning
      content = [Crig::Completion::ReasoningContent.text(draft.text)]
      content << Crig::Completion::ReasoningContent.redacted("") if draft.block.redacted?
      Crig::Completion::Reasoning.new(content)
    end

    private def indexed_call_content(draft : IndexedDraft, item : JSON::Any) : Crig::Completion::AssistantContent?
      return if draft.name.empty?
      function = indexed_function(draft)
      id = draft.id
      keep = item
      if id && @indexed_ids.includes?({draft.local?, id})
        id = nil
        keep = JSON::Any.new(nil)
      elsif id.nil? && @call_id_slot.nil?
        keep = JSON::Any.new(nil)
      end
      call = Crig::Completion::ToolCall.new(id || "", function, local: id.nil? || draft.local?)
      @indexed_ids << {call.local?, call.id}
      content = Crig::Completion::AssistantContent.new(Crig::Completion::AssistantContent::Kind::ToolCall, tool_call: call)
      keep.raw.nil? ? content : content.with_native(keep)
    end

    private def indexed_function(draft : IndexedDraft) : Crig::Completion::ToolFunction
      function = if draft.arguments.text.empty? && (announced = draft.arguments.announced)
                   Crig::Completion::ToolFunction.new(draft.name, announced)
                 else
                   Crig::Completion::ToolFunction.parse(draft.name, draft.arguments.text)
                 end
      function.invalid_arguments = draft.arguments.text if draft.arguments.overflowed?
      function
    end

    private def indexed_stream_call(items : Items, draft : IndexedDraft) : Nil
      return if draft.name.empty?
      indexed_start(items, draft)
      text = draft.arguments.text
      return if "null".starts_with?(text.strip) || text.bytesize <= draft.streamed
      rest = text.byte_slice(draft.streamed, text.bytesize - draft.streamed)
      draft.streamed = text.bytesize
      emit(items, Crig::Streaming::StreamEvent.arguments(draft.part, rest))
    end

    private def indexed_start(items : Items, draft : IndexedDraft) : Nil
      return if draft.started?
      draft.started = true
      emit(items, Crig::Streaming::StreamEvent.start(draft.part, draft.part_kind, draft.block.kind.call? ? draft.name : nil))
    end

    private def indexed_draft(index : UInt64) : IndexedDraft
      @indexed_open[index]? || raise indexed_not_open(index)
    end

    private def indexed_not_open(index : UInt64) : Crig::ProviderError
      Crig::ProviderError.response("the reply wrote to item #{index}, which is not open")
    end

    private def indexed_stated?(id : String?) : Bool
      !id.nil? && !id.empty? && id != "null"
    end

    private def indexed_edit_content(content : Crig::Completion::AssistantContent, &edit : JSON::Any -> JSON::Any) : Crig::Completion::AssistantContent
      if opaque = content.opaque
        return Crig::Completion::AssistantContent.opaque(Crig::Completion::Opaque.new(edit.call(opaque.item), opaque.replay?))
      end
      item = content.native_item
      item ? content.with_native(edit.call(item)) : content
    end

    private def indexed_canonical(content : Crig::Completion::AssistantContent) : Crig::Completion::AssistantContent
      if opaque = content.opaque
        Crig::Completion::AssistantContent.opaque(Crig::Completion::Opaque.new(opaque.item, false))
      else
        content.canonical
      end
    end

    private def indexed_ordered(parts : Array({Int32, Crig::Completion::AssistantContent}), canonical_from : Int32?) : Array(Crig::Completion::AssistantContent)
      parts.map! do |position, content|
        {position, canonical_from && position >= canonical_from ? indexed_canonical(content) : content}
      end
      if positions = @indexed_positions
        parts.sort_by! { |position, _| {positions.fetch(position, UInt64::MAX), position} }
      end
      if lead = @indexed_lead
        parts.sort_by! { |position, _| position == lead ? 0 : 1 }
      end
      parts.map(&.[1])
    end
  end
end
