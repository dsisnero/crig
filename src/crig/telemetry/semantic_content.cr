require "base64"
require "json"
require "../completion/message"

module Crig
  module Telemetry
    # The semantic-convention content DTOs recorded on `gen_ai.input.messages`
    # and `gen_ai.output.messages` when content telemetry is explicitly enabled
    # (upstream `telemetry::input_messages`/`output_messages`, #2390).
    #
    # The shapes are the convention's, not the provider's: a message is a role
    # and ordered parts (`text`, `tool_call`, `tool_call_response`, `reasoning`,
    # `uri`, `file`, `blob`), and an output message also states its finish
    # reason. Content can contain prompts, retrieved context and tool results,
    # so callers record it only after explicit consent.
    module SemanticContent
      # The conversation as the input-messages attribute states it.
      def self.input_messages(messages : Array(Crig::Completion::Message)) : String
        JSON.build do |json|
          json.array do
            messages.each { |message| input_message(json, message) }
          end
        end
      end

      # The assistant reply as the output-messages attribute states it. The
      # finish reason is `tool_call` when the reply called a tool and `unknown`
      # otherwise: normalized content does not retain the provider's reason, so
      # a clean stop is never claimed.
      def self.output_messages(content : Array(Crig::Completion::AssistantContent)) : String
        finish_reason = content.any?(&.kind.tool_call?) ? "tool_call" : "unknown"
        JSON.build do |json|
          json.array do
            json.object do
              json.field "role", "assistant"
              json.field "parts" do
                json.array do
                  content.each { |part| assistant_part(json, part) }
                end
              end
              json.field "finish_reason", finish_reason
            end
          end
        end
      end

      private def self.input_message(json : JSON::Builder, message : Crig::Completion::Message) : Nil
        json.object do
          json.field "role", message.role.to_s.downcase
          json.field "parts" do
            json.array do
              case message.role
              in .system?
                text_part(json, message.rag_text)
              in .user?
                message.content.each do |part|
                  user_part(json, part) if part.is_a?(Crig::Completion::UserContent)
                end
              in .assistant?
                message.content.each do |part|
                  assistant_part(json, part) if part.is_a?(Crig::Completion::AssistantContent)
                end
              end
            end
          end
        end
      end

      private def self.user_part(json : JSON::Builder, part : Crig::Completion::UserContent) : Nil
        case part.kind
        in .text?
          text_part(json, part.text.try(&.text))
        in .tool_result?
          tool_result_part(json, part.tool_result)
        in .image?
          image_part(json, part.image)
        in .audio?
          audio_part(json, part.audio)
        in .video?
          video_part(json, part.video)
        in .document?
          document_part(json, part.document)
        end
      end

      private def self.assistant_part(json : JSON::Builder, part : Crig::Completion::AssistantContent) : Nil
        case part.kind
        in .text?
          text_part(json, part.text.try(&.text))
        in .tool_call?
          tool_call_part(json, part.tool_call)
        in .reasoning?
          reasoning_parts(json, part.reasoning)
        in .image?
          image_part(json, part.image)
        in .opaque?
          nil # Provider-only items have no semantic content.
        end
      end

      private def self.text_part(json : JSON::Builder, text : String?) : Nil
        return unless text

        json.object do
          json.field "type", "text"
          json.field "content", text
        end
      end

      private def self.tool_call_part(json : JSON::Builder, call : Crig::Completion::ToolCall?) : Nil
        return unless call

        json.object do
          json.field "type", "tool_call"
          json.field "id", call.id
          json.field "name", call.function.name
          json.field("arguments") { json.raw(call.function.arguments.to_json) }
        end
      end

      private def self.tool_result_part(json : JSON::Builder, result : Crig::Completion::ToolResult?) : Nil
        return unless result

        json.object do
          json.field "type", "tool_call_response"
          json.field "id", result.call
          json.field "response" do
            if result.content.size == 1
              tool_result_content(json, result.content.first)
            else
              json.array { result.content.each { |content| tool_result_content(json, content) } }
            end
          end
        end
      end

      private def self.tool_result_content(json : JSON::Builder, content : Crig::Completion::ToolResultContent) : Nil
        case content.kind
        in .text?
          json.string(content.text.try(&.text) || "")
        in .json?
          json.raw((content.json_value || JSON::Any.new(nil)).to_json)
        in .image?
          image_part(json, content.image)
        end
      end

      private def self.reasoning_parts(json : JSON::Builder, reasoning : Crig::Completion::Reasoning?) : Nil
        return unless reasoning

        reasoning.content.each do |content|
          text = case content.kind
                 in .text?      then content.text
                 in .summary?   then content.summary
                 in .encrypted? then content.data
                 in .redacted?  then content.data
                 end
          next unless text

          json.object do
            json.field "type", "reasoning"
            json.field "content", text
          end
        end
      end

      private def self.image_part(json : JSON::Builder, image : Crig::Completion::Image?) : Nil
        return unless image

        mime = image.media_type.try { |media_type| Crig::Completion::MimeType.image_to_mime_type(media_type) }
        media_part(json, image.data, mime, "image")
      end

      private def self.audio_part(json : JSON::Builder, audio : Crig::Completion::Audio?) : Nil
        return unless audio

        mime = audio.media_type.try { |media_type| Crig::Completion::MimeType.audio_to_mime_type(media_type) }
        media_part(json, audio.data, mime, "audio")
      end

      private def self.video_part(json : JSON::Builder, video : Crig::Completion::Video?) : Nil
        return unless video

        mime = video.media_type.try { |media_type| Crig::Completion::MimeType.video_to_mime_type(media_type) }
        media_part(json, video.data, mime, "video")
      end

      private def self.document_part(json : JSON::Builder, document : Crig::Completion::Document?) : Nil
        return unless document

        mime = document.media_type.try { |media_type| Crig::Completion::MimeType.document_to_mime_type(media_type) }
        media_part(json, document.data, mime, "document")
      end

      # One media part: a URL is a `uri`, a provider file id is a `file`, bytes
      # and base64 (raw bytes re-encoded) are a `blob`, inline text is `text`,
      # and an unknown source projects nothing.
      private def self.media_part(
        json : JSON::Builder,
        data : Crig::Completion::DocumentSourceKind,
        mime_type : String?,
        modality : String,
      ) : Nil
        case data.kind
        in .url?
          media_object(json, "uri", mime_type, modality) { json.field "uri", data.string_value || "" }
        in .file_id?
          media_object(json, "file", mime_type, modality) { json.field "file_id", data.string_value || "" }
        in .base64?
          media_object(json, "blob", mime_type, modality) { json.field "content", data.string_value || "" }
        in .raw?
          encoded = Base64.strict_encode(data.bytes_value || Bytes.empty)
          media_object(json, "blob", mime_type, modality) { json.field "content", encoded }
        in .string?
          text_part(json, data.string_value)
        in .unknown?
          nil
        end
      end

      private def self.media_object(
        json : JSON::Builder,
        type : String,
        mime_type : String?,
        modality : String,
        &
      ) : Nil
        json.object do
          json.field "type", type
          json.field "mime_type", mime_type if mime_type
          json.field "modality", modality
          yield
        end
      end
    end
  end
end
