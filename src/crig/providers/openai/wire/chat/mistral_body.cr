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
          # `finalize` preserves the pinned provider parts: unknown provider
          # parts (including thinking) stay intact and only the shared media
          # envelopes are rebuilt into Mistral's own chunks.
          module MistralBody
            IMAGE    = "image_url"
            AUDIO    = "input_audio"
            DOCUMENT = "document_url"
            FILE     = "file"

            # The pinned native wire's finalizer. Unknown provider parts (including
            # thinking) stay intact; only the shared media envelopes are rebuilt.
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
          end
        end
      end
    end
  end
end
