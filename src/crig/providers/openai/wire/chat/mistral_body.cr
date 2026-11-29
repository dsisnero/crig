require "json"
require "../../../../completion"

module Crig
  module Providers
    module OpenAI
      module Wire
        module Chat
          # Mistral's Chat Completions body rewrite (upstream
          # `providers::openai::wire::chat::finalize_mistral`, #2538).
          #
          # The native `finalize` door preserves the pinned provider parts.
          # The legacy `apply` door takes text-only content as a plain string and
          # carries images, audio, documents and files as its own chunk array.
          # Content it has no chunk for fails here rather than reaching the API
          # with the part removed — the failure that used to drop an attached
          # image and answer a prompt the caller never sent (rig#2290).
          module MistralBody
            TEXT     = "text"
            IMAGE    = "image_url"
            AUDIO    = "input_audio"
            DOCUMENT = "document_url"
            FILE     = "file"
            REFUSAL  = "refusal"

            # The pinned native wire's finalizer. Unknown provider parts (including
            # thinking) stay intact; only the shared media envelopes are rebuilt.
            # `apply` below retains the public v0.43 typed compatibility contract.
            def self.finalize(body : JSON::Any) : JSON::Any
              map = body.as_h? || return body
              relax_tool_choice(map)
              map["messages"]?.try(&.as_a?).try &.each do |message|
                parts = message.as_h?.try(&.["content"]?).try(&.as_a?)
                parts.try &.map! { |part| native_chunk(part) }
              end
              body
            end

            private def self.native_chunk(part : JSON::Any) : JSON::Any
              object = part.as_h? || return part
              case object["type"]?.try(&.as_s?)
              when IMAGE
                JSON::Any.new({"type" => JSON::Any.new(IMAGE), IMAGE => object[IMAGE]? || JSON::Any.new(nil)})
              when AUDIO
                data = object[AUDIO]?.try(&.as_h?).try(&.["data"]?).try(&.as_s?)
                JSON::Any.new({"type" => JSON::Any.new(AUDIO), AUDIO => JSON::Any.new(data)})
              when FILE
                file = object[FILE]?.try(&.as_h?)
                if data = file.try(&.["file_data"]?).try(&.as_s?)
                  name = file.try(&.["filename"]?).try(&.as_s?)
                  JSON::Any.new({"type" => JSON::Any.new(DOCUMENT), DOCUMENT => JSON::Any.new(data), "document_name" => JSON::Any.new(name)})
                else
                  id = file.try(&.["file_id"]?).try(&.as_s?)
                  JSON::Any.new({"type" => JSON::Any.new(FILE), "file_id" => JSON::Any.new(id)})
                end
              else
                part
              end
            end

            # Rewrite one body in place: the forced tool-choice spelling and
            # relaxation, then every message's content and the assistant
            # schema fields. Unsupported content raises a conversion error.
            def self.apply(body : JSON::Any) : JSON::Any
              map = body.as_h? || return body

              spell_forced_tool_choice(map)
              relax_tool_choice(map)

              if messages = map["messages"]?.try(&.as_a?)
                messages.each { |message| rewrite_message(message) }
              end
              body
            end

            # Mistral spells the "must call some tool" mode `any`.
            private def self.spell_forced_tool_choice(map : Hash(String, JSON::Any)) : Nil
              return unless map["tool_choice"]?.try(&.as_s?) == "required"

              map["tool_choice"] = JSON::Any.new("any")
            end

            # Mistral rejects a forced tool call beside a JSON response
            # format, so the choice relaxes instead of the schema being
            # discarded. Text formats are exempt.
            private def self.relax_tool_choice(map : Hash(String, JSON::Any)) : Nil
              choice = map["tool_choice"]?
              return unless choice

              spelling = choice.as_s?
              forces_a_call = spelling != "auto" && spelling != "none"
              tools = map["tools"]?.try(&.as_a?)
              format = map["response_format"]?.try(&.as_h?).try(&.["type"]?).try(&.as_s?)
              structured = format == "json_schema" || format == "json_object"
              if forces_a_call && structured && (list = tools) && !list.empty?
                map["tool_choice"] = JSON::Any.new("auto")
              end
            end

            private def self.rewrite_message(message : JSON::Any) : Nil
              object = message.as_h?
              return unless object

              if content = object["content"]?
                object["content"] = mistral_content(content)
              end

              return unless object["role"]?.try(&.as_s?) == "assistant"

              object["content"] = JSON::Any.new("") unless object.has_key?("content")
              # `prefix` is part of Mistral's assistant message schema, and
              # Mistral rejects unknown assistant fields, so hidden reasoning
              # cannot be echoed back.
              object["prefix"] = JSON::Any.new(false) unless object.has_key?("prefix")
              object.delete("reasoning_content")
            end

            # Text-only arrays flatten to one string (even when a payload is
            # missing, which is why the tag decides); a mixed array becomes
            # Mistral's own chunks.
            private def self.mistral_content(part : JSON::Any) : JSON::Any
              parts = part.as_a? || return part
              if parts.all? { |entry| text_part?(entry) }
                return JSON::Any.new(parts.compact_map { |entry| part_text(entry) }.join)
              end

              JSON::Any.new(parts.map { |entry| chunk(entry) })
            end

            # Identify text and refusal parts by tag, falling back to payload
            # keys without a tag. An explicit non-text tag prevents flattening
            # even when a text key is present.
            private def self.text_part?(part : JSON::Any) : Bool
              case part["type"]?.try(&.as_s?)
              when nil           then !part_text(part).nil?
              when TEXT, REFUSAL then true
              else                    false
              end
            end

            private def self.part_text(part : JSON::Any) : String?
              part["text"]?.try(&.as_s?) || part["refusal"]?.try(&.as_s?)
            end

            # ameba:disable Metrics/CyclomaticComplexity
            private def self.chunk(part : JSON::Any) : JSON::Any
              object = part.as_h?
              kind = object.try(&.["type"]?).try(&.as_s?)
              case kind
              when TEXT, REFUSAL
                text = part_text(part) ||
                       raise unsupported("a #{kind} content part carrying no #{kind}")
                JSON::Any.new({"type" => JSON::Any.new(TEXT), "text" => JSON::Any.new(text)})
              when IMAGE
                image = object.try(&.[IMAGE]?) ||
                        raise unsupported("an image content part carrying no `#{IMAGE}` payload")
                JSON::Any.new({"type" => JSON::Any.new(IMAGE), IMAGE => image})
              when AUDIO
                audio_chunk(object || {} of String => JSON::Any)
              when FILE
                file_chunk(object || {} of String => JSON::Any)
              when DOCUMENT
                document_chunk(object || {} of String => JSON::Any)
              when nil
                text = part_text(part) || raise unsupported("untyped message content")
                JSON::Any.new({"type" => JSON::Any.new(TEXT), "text" => JSON::Any.new(text)})
              else
                raise unsupported("`#{kind}` message content")
              end
            end

            # Mistral takes the audio as a base64 string, not the shared
            # `{data, format}` object.
            private def self.audio_chunk(object : Hash(String, JSON::Any)) : JSON::Any
              payload = object[AUDIO]? ||
                        raise unsupported("an audio content part carrying no `#{AUDIO}` payload")
              data = payload.as_s? ||
                     payload.as_h?.try(&.["data"]?).try(&.as_s?) ||
                     raise unsupported("an audio content part whose `#{AUDIO}` payload is not base64 data")
              JSON::Any.new({"type" => JSON::Any.new(AUDIO), AUDIO => JSON::Any.new(data)})
            end

            # Rebuild the file envelope: an inline document becomes
            # `document_url` (with its name in Mistral's own optional field),
            # a provider file id stays a `file` reference. Already-converted
            # parts pass through, so finalization is idempotent.
            private def self.file_chunk(object : Hash(String, JSON::Any)) : JSON::Any
              if file_id = object["file_id"]?.try(&.as_s?)
                return JSON::Any.new({"type" => JSON::Any.new(FILE), "file_id" => JSON::Any.new(file_id)})
              end

              file = object[FILE]?.try(&.as_h?)
              data = file.try(&.["file_data"]?).try(&.as_s?)
              filename = file.try(&.["filename"]?).try(&.as_s?)
              file_id = file.try(&.["file_id"]?).try(&.as_s?)

              if data
                document = {"type" => JSON::Any.new(DOCUMENT), DOCUMENT => JSON::Any.new(data)}
                document["document_name"] = JSON::Any.new(filename) if filename
                JSON::Any.new(document)
              elsif file_id
                JSON::Any.new({"type" => JSON::Any.new(FILE), "file_id" => JSON::Any.new(file_id)})
              else
                raise unsupported("a file content part carrying neither `file_data` nor `file_id`")
              end
            end

            # Accept already-converted document parts, so finalization is
            # idempotent.
            private def self.document_chunk(object : Hash(String, JSON::Any)) : JSON::Any
              url = object[DOCUMENT]? ||
                    raise unsupported("a document content part carrying no `#{DOCUMENT}`")
              document = {"type" => JSON::Any.new(DOCUMENT), DOCUMENT => url}
              if name = object["document_name"]?
                document["document_name"] = name
              end
              JSON::Any.new(document)
            end

            private def self.unsupported(what : String) : Crig::EncodeError
              Crig::EncodeError.request(
                "Mistral cannot carry #{what}. Mistral messages accept text, `#{IMAGE}`, " \
                "`#{AUDIO}`, `#{DOCUMENT}` and `#{FILE}` content; convert the content to " \
                "one of those before sending it."
              )
            end
          end
        end
      end
    end
  end
end
