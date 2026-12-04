require "../../../../completion/message"

module Crig::Providers::OpenAI::Wire::Chat
  # Portable user parts contain no provider replay metadata. Assistant items
  # leave through HistoryEncoder's replay door.
  class UserEncoder
    alias Message = Crig::Providers::OpenAI::Chat::Message
    alias UserContent = Crig::Providers::OpenAI::Chat::UserContent
    alias FileData = Crig::Providers::OpenAI::Chat::FileData
    alias ToolResultContent = Crig::Providers::OpenAI::Chat::ToolResultContent
    alias ToolResultContentValue = Crig::Providers::OpenAI::Chat::ToolResultContentValue

    # ameba:disable Metrics/CyclomaticComplexity
    def self.messages(
      content : Array(Crig::Completion::UserContent),
      ids : Crig::Providers::Internal::WireIds,
      tool_result_array_content : Bool = false,
      supports_image_tool_results : Bool = false,
      allow_linked_pdfs : Bool = false,
    ) : Array(Message)
      messages = [] of Message
      pending_user_content = [] of UserContent

      content.each do |user_content|
        case user_content.kind
        in .text?
          text = user_content.text.try(&.text) || ""
          pending_user_content << UserContent.text(text)
        in .image?
          image = user_content.image || raise Crig::EncodeError.request("Missing image content")
          case image.data.kind
          in .url?
            url = image.data.string_value || raise Crig::EncodeError.request("OpenAI image URL is missing")
            pending_user_content << UserContent.image(url, image.detail.try(&.to_s.downcase) || "auto")
          in .base64?
            media_type = image.media_type.try { |value| Crig::Completion::MimeType.image_to_mime_type(value) } ||
                         raise Crig::EncodeError.request("OpenAI Image URI must have media type")
            detail = image.detail || Crig::Completion::ImageDetail::Auto
            data = image.data.string_value || raise Crig::EncodeError.request("OpenAI base64 image is missing")
            pending_user_content << UserContent.image("data:#{media_type};base64,#{data}", detail.to_s.downcase)
          in .raw?, .string?, .file_id?, .unknown?
            raise Crig::EncodeError.request("Unsupported document type: #{image.data.kind}")
          end
        in .document?
          document = user_content.document || raise Crig::EncodeError.request("Missing document content")
          pending_user_content << document_user_content(document, allow_linked_pdfs)
        in .audio?
          audio = user_content.audio || raise Crig::EncodeError.request("Missing audio content")
          case audio.data.kind
          in .base64?
            data = audio.data.string_value || raise Crig::EncodeError.request("OpenAI audio data is missing")
            pending_user_content << UserContent.audio(
              data,
              Crig::Completion::MimeType.audio_to_mime_type(audio.media_type || Crig::Completion::AudioMediaType::MP3).sub("audio/", ""),
            )
          in .url?, .raw?, .file_id?, .unknown?, .string?
            raise Crig::EncodeError.request("URLs are not supported for audio")
          end
        in .tool_result?
          tool_result = user_content.tool_result || raise Crig::EncodeError.request("Missing tool result content")
          unless pending_user_content.empty?
            messages << Message.user(Crig::OneOrMany(UserContent).many(pending_user_content))
            pending_user_content = [] of UserContent
          end
          parts = tool_result.content.to_a.map do |entry|
            if text = entry.text
              ToolResultContent.from_string(text.text)
            elsif value = entry.json_value
              ToolResultContent.from_string(value.to_json)
            elsif image = entry.image
              if supports_image_tool_results
                ToolResultContent.image(tool_result_image_url(image))
              else
                # Reject unsupported images instead of silently removing
                # tool output (upstream #2613).
                raise Crig::EncodeError.request(
                  "this provider does not accept an image in a tool result. " \
                  "Official OpenAI refuses it on Chat Completions (and the GPT-5 " \
                  "family accepts the request while ignoring the image); use the " \
                  "Responses API, which carries images in `function_call_output`, " \
                  "or a server that sets `SUPPORTS_IMAGE_TOOL_RESULTS` " \
                  "(llama.cpp does)",
                )
              end
            else
              raise Crig::EncodeError.request("OpenAI tool-result content carries no usable value")
            end
          end
          # An image cannot be flattened to a string, so array form is
          # forced regardless of `tool_result_array_content`.
          content_value = if parts.any?(&.has_image?) || tool_result_array_content
                            ToolResultContentValue.from_parts(parts)
                          else
                            ToolResultContentValue.from_string(parts.compact_map(&.as_text?).join('\n'))
                          end
          messages << Message.tool_result(ids.spell(tool_result.call), content_value)
        in .video?
          video = user_content.video || raise Crig::EncodeError.request("Missing video content")
          pending_user_content << video_user_content(video)
        end
      end

      unless pending_user_content.empty?
        messages << Message.user(Crig::OneOrMany(UserContent).many(pending_user_content))
      end

      messages
    end

    # The `image_url` a tool-result image becomes. Error messages never
    # expose raw image bytes (upstream #2613).
    private def self.tool_result_image_url(image : Crig::Completion::Image) : String
      case image.data.kind
      in .url?
        image.data.string_value || raise Crig::EncodeError.request("OpenAI tool-result image URL is missing")
      in .base64?
        media_type = image.media_type || raise Crig::EncodeError.request(
          "a base64 image in a tool result needs a media type to build its data URI")
        data = image.data.string_value || raise Crig::EncodeError.request("OpenAI tool-result base64 image is missing")
        "data:#{Crig::Completion::MimeType.image_to_mime_type(media_type)};base64,#{data}"
      in .raw?
        raise Crig::EncodeError.request("raw image bytes are not supported in a tool result; encode as base64 first")
      in .file_id?
        raise Crig::EncodeError.request("a provider-side file id is not supported in a tool result on this surface; use a URL or base64")
      in .string?, .unknown?
        raise Crig::EncodeError.request("this image carries no usable source; use a URL or base64")
      end
    end

    # The `video_url` part a video becomes: a URL as it is, base64 bytes
    # as a data URI in their own mime type. A source a string cannot
    # carry is refused (upstream's `message::UserContent::Video` arm).
    private def self.video_user_content(video : Crig::Completion::Video) : UserContent
      data = video.data
      case data.kind
      in .url?
        UserContent.video(data.string_value || raise Crig::EncodeError.request("Video has no data"))
      in .base64?
        media_type = video.media_type || raise Crig::EncodeError.request(
          "Video media type required for base64 encoding")
        bytes = data.string_value || raise Crig::EncodeError.request("Video has no data")
        mime = Crig::Completion::MimeType.video_to_mime_type(media_type)
        UserContent.video("data:#{mime};base64,#{bytes}")
      in .raw?
        raise Crig::EncodeError.request("Raw bytes not supported for video, encode as base64 first")
      in .file_id?
        raise Crig::EncodeError.request("File IDs are not supported for video")
      in .string?
        raise Crig::EncodeError.request("String source not supported for video")
      in .unknown?
        raise Crig::EncodeError.request("Video has no data")
      end
    end

    # The `file` part a PDF or provider file-id document becomes, or a
    # literal text part for a non-PDF document (upstream #2613).
    private def self.document_user_content(document : Crig::Completion::Document, allow_linked_pdfs : Bool) : UserContent
      data = document.data
      if data.kind.file_id?
        return UserContent.file(FileData.new(file_id: data.string_value))
      end
      if document.media_type == Crig::Completion::DocumentMediaType::PDF
        if allow_linked_pdfs && data.kind.url?
          return UserContent.file(FileData.new(file_data: data.string_value, filename: "document.pdf"))
        end
        unless data.kind.base64?
          raise Crig::EncodeError.request("A PDF document must be base64 or a provider file id")
        end
        return UserContent.file(FileData.new(
          file_data: "data:application/pdf;base64,#{data.string_value || ""}",
          filename: "document.pdf",
        ))
      end
      case data.kind
      in .base64?, .string?
        UserContent.text(data.string_value || raise Crig::EncodeError.request("Document text is missing"))
      in .url?, .raw?, .unknown?
        raise Crig::EncodeError.request("Documents must be base64 or a string")
      in .file_id?
        UserContent.file(FileData.new(file_id: data.string_value))
      end
    end
  end
end
