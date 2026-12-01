require "./generate_content_fields"
require "./generate_content_answer"

module Crig::Providers::Gemini::Wire
  # Candidate grounding and recitation metadata projected onto indexed text.
  module GenerateContentCitations
    alias N = GenerateContentFields
    alias C = Crig::Completion
    alias Placed = Array({UInt64, UInt64}?)
    alias Citation = {UInt64, Crig::Wire::WireCitation}

    def self.add(left : UInt64, right : UInt64) : UInt64?
      left + right if right <= UInt64::MAX - left
    end

    def self.grounding(metadata : JSON::Any, placed : Placed, answer : GenerateContentAnswer, streamed : Bool) : Array(Citation)
      chunks = N.array(metadata, "groundingChunks")
      N.array(metadata, "groundingSupports").compact_map do |support|
        scores = N.array(support, "confidenceScores")
        sources = N.array(support, "groundingChunkIndices").each_with_index.compact_map do |chunk, position|
          index = chunk.as_i64?
          next unless index && index >= 0 && index < chunks.size
          source = chunk_source(chunks[index.to_i]) || next
          score = scores[position]?.try(&.as_f?)
          score ? source.confidence(score.to_f32) : source
        end.to_a
        next if sources.empty?
        segment = N.value(support, "segment") || next
        position = segment(segment, placed, answer, streamed) || next
        {position[0], Crig::Wire::WireCitation.new(position[1], sources)}
      end
    end

    private def self.segment(segment : JSON::Any, placed : Placed, answer : GenerateContentAnswer, streamed : Bool) : {UInt64, Crig::Wire::WireSpan}?
      start = N.offset(segment, "startIndex") || 0_u64
      stop = N.offset(segment, "endIndex") || 0_u64
      return if stop < start
      size = stop - start
      part = N.offset(segment, "partIndex") || 0_u64
      in_part = in_part(placed, part, start)
      in_answer = answer.locate(start)
      quoted = N.str(segment, "text").presence
      found = if quoted
                quoted_position(answer, in_part, in_answer, start, size, quoted)
              else
                streamed ? in_answer : in_part || in_answer
              end
      return unless found
      index, position = found
      finish = add(position, size) || return
      span = Crig::Wire::WireSpan.new(position, finish, Crig::Wire::SpanUnit::Bytes)
      {index, quoted ? span.quoted(quoted) : span}
    end

    private def self.in_part(placed : Placed, part : UInt64, start : UInt64) : {UInt64, UInt64}?
      position = part < placed.size.to_u64 ? placed[part.to_i] : nil
      position.try { |index, offset| add(offset, start).try { |at_start| {index, at_start} } }
    end

    private def self.quoted_position(answer : GenerateContentAnswer, in_part : {UInt64, UInt64}?, in_answer : {UInt64, UInt64}?, start : UInt64, size : UInt64, quoted : String) : {UInt64, UInt64}?
      [in_part, in_answer].compact.find { |index, offset| answer.holds?(index, offset, size, quoted) } ||
        answer.find(quoted, in_part.try { |index, offset| answer.absolute(index, offset) } || start) || in_part || in_answer
    end

    private def self.chunk_source(chunk : JSON::Any) : C::Source?
      kind = %w[web retrievedContext maps].find { |key| !N.value(chunk, key).nil? } || return
      fields = N.value(chunk, kind)
      location = if uri = N.str(fields, "uri")
                   C::SourceLocation.url(uri)
                 elsif kind == "retrievedContext"
                   C::SourceLocation.document(id: N.str(fields, "documentName"))
                 else
                   return
                 end
      source = C::Source.new(location)
      if title = N.str(fields, "title")
        source = source.title(title)
      end
      if kind == "retrievedContext" && (text = N.str(fields, "text"))
        source = source.cited_text(text)
      end
      source
    end

    def self.recitations(metadata : JSON::Any, answer : GenerateContentAnswer) : Array(Citation)
      gemini = N.array(metadata, "citationSources").compact_map do |citation|
        start = N.offset(citation, "startIndex") || 0_u64
        stop = N.offset(citation, "endIndex") || next
        next if stop < start
        index, position = answer.locate(start) || next
        finish = add(position, stop - start) || next
        source = recitation_source(citation) || next
        {index, Crig::Wire::WireCitation.new(Crig::Wire::WireSpan.new(position, finish, Crig::Wire::SpanUnit::Bytes), [source])}
      end
      first = answer.blocks.first?.try(&.[0])
      vertex = N.array(metadata, "citations").compact_map do |citation|
        next unless first
        source = recitation_source(citation) || next
        {first, Crig::Wire::WireCitation.new(nil, [source])}
      end
      gemini + vertex
    end

    private def self.recitation_source(citation : JSON::Any) : C::Source?
      uri = N.str(citation, "uri") || return
      source = C::Source.new(C::SourceLocation.url(uri))
      (title = N.str(citation, "title")) ? source.title(title) : source
    end
  end
end
