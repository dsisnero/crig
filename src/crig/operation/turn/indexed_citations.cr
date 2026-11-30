module Crig::Operation
  class Turn
    # Open text resolves at closure; ended text lives in the queue or the fold.
    def cite_item(items : Items, index : UInt64, citations : Array(Crig::Wire::WireCitation), replace : Bool) : Nil
      if draft = @indexed_open[index]?
        unless draft.block.kind.text?
          dropped_citations(index, "item is not text")
          return
        end
        if replace
          draft.citations = citations.dup
        else
          draft.citations.concat(citations)
        end
        return
      end
      unless position = @indexed_ended[index]?
        dropped_citations(index, "reply never opened item")
        return
      end
      items.each_with_index do |item, offset|
        event = item.event
        next unless event && event.event.end? && event.part.index == position
        if content = event.content
          updated = indexed_cite_content(content, citations, replace, index)
          items[offset] = Crig::Streaming::Item(Crig::Streaming::StreamEvent).event(Crig::Streaming::StreamEvent.ended(event.part, updated))
        end
        return
      end
      if content = @choice[position]?
        @choice[position] = indexed_cite_content(content, citations, replace, index)
      else
        dropped_citations(index, "item is not text")
      end
    end

    private def indexed_cite_content(content : Crig::Completion::AssistantContent, citations : Array(Crig::Wire::WireCitation), replace : Bool, index : UInt64) : Crig::Completion::AssistantContent
      unless text = content.text
        dropped_citations(index, "item is not text")
        return content
      end
      kept = replace ? [] of Crig::Completion::Citation : text.citations
      updated = text.attach_citations(kept, citations)
      Crig::Completion::AssistantContent.new(Crig::Completion::AssistantContent::Kind::Text, text: updated)
    end

    private def dropped_citations(index : UInt64, reason : String) : Nil
      Log.warn { "#{@origin.provider} item #{index}: dropped citations (#{reason})" }
    end
  end
end
