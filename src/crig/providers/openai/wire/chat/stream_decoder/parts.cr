module Crig::Providers::OpenAI::Wire::Chat
  class StreamDecoder
    private def part(part : JSON::Any, writer : Writer) : Nil
      case kind = N.str(part, "type")
      when "text", "refusal"
        write(false, N.str(part, kind == "text" ? "text" : "refusal") || "", writer)
      when "thinking"
        thinking = N.value(part, "thinking")
        text = thinking.try(&.as_a?).try(&.compact_map { |chunk| N.str(chunk, "text") }.join) || thinking.try(&.as_s?) || ""
        write(true, text, writer)
      when "image_url" then image(part, writer)
      else
        if kind.nil? && (text = N.str(part, "text"))
          write(false, text, writer)
          return
        end
        close_writing(writer)
        if citation = Reported.reference(part)
          if at = @last_text
            writer.cite(at, citation)
          else
            @turn_citations << citation
          end
        end
        writer.whole(writer.fresh_index, Block.opaque(true), part, "")
      end
    end

    private def image(part : JSON::Any, writer : Writer) : Nil
      url = (N.at(part, "image_url", "url") || N.value(part, "image_url")).try(&.as_s?) || ""
      inline = url.starts_with?("data:") ? url[5..].partition(";base64,") : nil
      image = if inline && inline[1] != ""
                C::Image.base64("", C::MimeType.image_from_mime_type(inline[0]))
              else
                C::Image.new(C::DocumentSourceKind.url(url))
              end
      close_writing(writer)
      writer.whole(writer.fresh_index, Block.image(image), part, inline && inline[1] != "" ? inline[2] : "")
    end
  end
end
