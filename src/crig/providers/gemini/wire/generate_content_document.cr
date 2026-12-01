require "json"
require "../../../wire/document"
require "./generate_content_frame"

module Crig
  module Providers
    module Gemini
      module Wire
        # The `generateContent` body a stream of chunks adds up to (upstream
        # `providers/gemini/streaming/document.rs`): a streamed reply's `raw` is
        # the body a unary reply's bytes are, so one reading of `raw` serves
        # both. The REST, Vertex AI and gRPC wires of this family share it.
        #
        # Candidates are kept by their `index`. Their parts append, and a text
        # part continues the text part before it while `thought` stays the same,
        # as the unary body states a run of text as one part: its text appends,
        # a signature joins it unless both carry one, and its other fields
        # replace. An empty text part with no signature carries nothing. A part
        # that holds only a signature joins the part before it, or waits for the
        # next one. `citationMetadata.citationSources` append, `promptFeedback`
        # keeps its first value, and every other field keeps its last non-null
        # one, a `null` only filling an absent field. A reply that stated no
        # chunk has no document.
        #
        # It routes by the wire's own frame vocabulary (`GenerateContentFrame`)
        # and folds the fields the provider stated, as upstream keeps the chunk
        # verbatim, so a part the typed body does not model is still recorded.
        class GenerateContentDocument
          include Crig::Wire::Document::Reassemble(Crig::HttpClient::WireFrame)

          # The body's fields so far.
          @document = {} of String => JSON::Any
          # The `index` of each candidate held, in the order it arrived.
          @indices = [] of Int64
          # Signatures that arrived alone before any part of their candidate,
          # which the candidate's next part takes.
          @signatures = [] of {Int64, String}

          # Fold one chunk into the document, routing it as the decoder does. A
          # frame the wire does not model adds nothing; the driver reports what
          # the decoder makes of one.
          def absorb(frame : Crig::HttpClient::WireFrame) : Nil
            chunk = GenerateContentFrame.route(frame.as_str)
            fields = chunk.try(&.as_h?) || return

            absorb_chunk(fields)
          end

          # The document the chunks add up to: `null` when they stated none.
          def finish : JSON::Any
            @document.empty? ? JSON::Any.new(nil) : JSON::Any.new(@document)
          end

          private def absorb_chunk(chunk : Hash(String, JSON::Any)) : Nil
            chunk.each do |key, value|
              case key
              when "candidates"
                # Candidates of another type fail the decoder; the document
                # keeps the ones it holds.
                if candidates = value.as_a?
                  candidates.each_with_index do |candidate, position|
                    absorb_candidate(position, candidate)
                  end
                end
              when "promptFeedback"
                # The first feedback a reply states is its own.
                held = @document[key]?
                @document[key] = value if held.nil? || held.raw.nil?
              else
                set(@document, key, value)
              end
            end
          end

          # Fold one streamed candidate into the candidate of its `index`.
          private def absorb_candidate(position : Int32, candidate : JSON::Any) : Nil
            fields = candidate.as_h? || return
            index = candidate_index(fields, position)
            candidates = list_slot(@document, "candidates")
            at = @indices.index(index)
            unless at
              @indices << index
              candidates << JSON::Any.new({} of String => JSON::Any)
              at = candidates.size - 1
            end
            held = candidates[at].as_h?
            return unless held

            fields.each do |key, value|
              case key
              when "content"
                if content = value.as_h?
                  content_into(object_slot(held, "content"), content, index)
                end
              when "citationMetadata"
                if citations = value.as_h?
                  citation_metadata(held, citations)
                end
              else
                set(held, key, value)
              end
            end
          end

          # The `index` a candidate states, which the wire writes as a
          # non-negative integer; a candidate that states none takes the position
          # it arrived in (upstream `Value::as_u64`).
          private def candidate_index(fields : Hash(String, JSON::Any), position : Int32) : Int64
            stated = fields["index"]?.try(&.as_i64?)
            return stated if stated && stated >= 0

            position.to_i64
          end

          # Fold a streamed candidate's `content` into the content held so far.
          private def content_into(held : Hash(String, JSON::Any), content : Hash(String, JSON::Any), index : Int64) : Nil
            content.each do |key, value|
              more = value.as_a?
              if more.nil? || key != "parts"
                set(held, key, value)
                next
              end

              parts = list_slot(held, "parts")
              more.each { |part| part_into(parts, part, index) }
            end
          end

          # Append one streamed part, joining the part before it where the unary
          # body states them as one.
          private def part_into(parts : Array(JSON::Any), part : JSON::Any, index : Int64) : Nil
            fields = part.as_h?
            unless fields
              # A part that is no object carries nothing to join.
              parts << part
              return
            end

            signature = fields["thoughtSignature"]?.try(&.as_s?).presence
            if text = fields["text"]?.try(&.as_s?)
              # An empty part that carries no signature carries nothing.
              return if text.empty? && signature.nil?
              return if continues_run(parts, fields, signature)
            elsif joins_an_earlier_signature(parts, fields, signature, index)
              return
            end

            if at = @signatures.index { |(waiting, _)| waiting == index }
              pending = @signatures.delete_at(at)[1]
              fields["thoughtSignature"] = JSON::Any.new(pending) unless fields.has_key?("thoughtSignature")
            end
            parts << part
          end

          # Continue the text part before this one, when it holds text of the
          # same kind and neither carries a signature the other would lose.
          # Answers whether the part joined it instead of standing alone.
          private def continues_run(parts : Array(JSON::Any), fields : Hash(String, JSON::Any), signature : String?) : Bool
            last = parts.last?.try(&.as_h?)
            return false unless last

            text_held = !last["text"]?.try(&.as_s?).nil?
            same_kind = thought?(last) == thought?(fields)
            keep_signature = signed?(last) && !signature.nil?
            joined = text_held && same_kind && !keep_signature
            return false unless joined

            self.class.merge_part(last, fields)
            true
          end

          # A part that holds only a signature joins the part before it, or waits
          # for the part after it. Answers whether it went there.
          private def joins_an_earlier_signature(
            parts : Array(JSON::Any),
            fields : Hash(String, JSON::Any),
            signature : String?,
            index : Int64,
          ) : Bool
            return false if holds_content?(fields) || signature.nil?

            if last = parts.last?.try(&.as_h?)
              last["thoughtSignature"] = JSON::Any.new(signature.as(String))
            else
              @signatures << {index, signature.as(String)}
            end
            true
          end

          # Whether the part is reasoning rather than answer text.
          private def thought?(fields : Hash(String, JSON::Any)) : Bool
            fields["thought"]?.try(&.as_bool?) == true
          end

          # Whether `part` holds a non-empty signature.
          private def signed?(fields : Hash(String, JSON::Any)) : Bool
            signature = fields["thoughtSignature"]?.try(&.as_s?)
            !signature.nil? && !signature.empty?
          end

          # The keys a part may hold and still carry nothing of its own.
          BARE_PART_KEYS = %w[thought thoughtSignature partMetadata]

          # Whether the part holds anything beyond its own markers.
          private def holds_content?(fields : Hash(String, JSON::Any)) : Bool
            fields.keys.any? { |key| !BARE_PART_KEYS.includes?(key) }
          end

          # Merge a streamed part into the part held so far (upstream
          # `streaming.rs::merge_part`): the text appends, a non-empty
          # `thoughtSignature` replaces the one held, and any other field
          # replaces its namesake.
          def self.merge_part(held : Hash(String, JSON::Any), part : Hash(String, JSON::Any)) : Nil
            part.each do |key, value|
              if key == "text" && (text = held[key]?.try(&.as_s?)) && (more = value.as_s?)
                held[key] = JSON::Any.new(text + more)
              elsif key != "thoughtSignature" || value.as_s? != ""
                held[key] = value
              end
            end
          end

          def self.merge_part(item : JSON::Any, part : JSON::Any) : JSON::Any
            held = item.as_h?
            more = part.as_h?
            return part.clone unless held && more
            merge_part(held, more)
            item
          end

          # `citationMetadata` of a candidate: its sources append, and any other
          # field keeps its last non-null value.
          private def citation_metadata(held : Hash(String, JSON::Any), citations : Hash(String, JSON::Any)) : Nil
            metadata = object_slot(held, "citationMetadata")
            citations.each do |key, value|
              sources = metadata[key]?.try(&.as_a?)
              more = value.as_a?
              if key == "citationSources" && sources && more
                sources.concat(more)
              else
                set(metadata, key, value)
              end
            end
          end

          # Set `key` to `value`: a non-null value replaces, and `null` only
          # fills an absent key.
          private def set(map : Hash(String, JSON::Any), key : String, value : JSON::Any) : Nil
            map[key] = value if !value.raw.nil? || !map.has_key?(key)
          end

          # The list at `key`, made empty when it is absent or of another type.
          private def list_slot(map : Hash(String, JSON::Any), key : String) : Array(JSON::Any)
            items = map[key]?.try(&.as_a?)
            unless items
              items = [] of JSON::Any
              map[key] = JSON::Any.new(items)
            end
            items
          end

          # The object at `key`, made empty when it is absent or of another
          # type.
          private def object_slot(map : Hash(String, JSON::Any), key : String) : Hash(String, JSON::Any)
            fields = map[key]?.try(&.as_h?)
            unless fields
              fields = {} of String => JSON::Any
              map[key] = JSON::Any.new(fields)
            end
            fields
          end
        end
      end
    end
  end
end
