module Crig::Completion::History
  class MediaAdapter
    def initialize(@target : ReplayTarget, @model : String, @accepts : Accepts)
    end

    def user(content : Array(UserContent), ids : Renamed) : Array(Message)
      shaped = [] of UserContent
      attached = [] of Image
      content.each do |part|
        if result = part.tool_result
          shaped << result_part(result, ids, attached)
        elsif part.kind.text?
          shaped << part unless part.text.try(&.text.strip.empty?)
        else
          case carried = media_part(part)
          in UserContent
            shaped << carried
          in String
            shaped << UserContent.text(carried) unless shaped.last?.try(&.text.try(&.text)) == carried
          end
        end
      end
      messages = [] of Message
      messages << Message.user(shaped) unless shaped.empty?
      unless attached.empty?
        parts = [UserContent.text(TOOL_IMAGES_HEADING)] + attached.map { |image| UserContent.new(UserContent::Kind::Image, image: image) }
        messages << Message.user(parts)
      end
      messages
    end

    private def result_part(result : ToolResult, ids : Renamed, attached : Array(Image)) : UserContent
      id = ids.answer(result) || result.call
      parts = result_images(result.content, attached)
      parts = result_parts(parts, @accepts.tool_result_images? || @target.result_parts?(@model), result.error?)
      provider = result.provider.try { |identity| ProviderCallId.new(id, identity.item_id) }
      result = ToolResult.new(id, result.name, parts, provider, result.error?, local: result.local? || ids.issued?(id))
      UserContent.new(UserContent::Kind::ToolResult, tool_result: result)
    end

    private def media_part(part : UserContent) : UserContent | String
      case part.kind
      in .image?
        image = normalize(part.image || raise MessageError.new("Missing image"))
        return UserContent.new(UserContent::Kind::Image, image: image) if sends?(image, Place::User)
        @accepts.user_images? ? IMAGE_UNSENDABLE : USER_IMAGE_OMITTED
      in .audio?
        audio = part.audio || raise MessageError.new("Missing audio")
        audio = Audio.new(source(audio.data), audio.media_type, audio.additional_params)
        if !audio.data.kind.unknown? && @target.encodes(@model, Media.new(audio))
          return UserContent.new(UserContent::Kind::Audio, audio: audio)
        end
        AUDIO_UNSENDABLE
      in .video?
        video = part.video || raise MessageError.new("Missing video")
        video = Video.new(source(video.data), video.media_type, video.additional_params)
        if !video.data.kind.unknown? && @target.encodes(@model, Media.new(video))
          return UserContent.new(UserContent::Kind::Video, video: video)
        end
        VIDEO_UNSENDABLE
      in .document?
        document_part(part.document || raise MessageError.new("Missing document"))
      in .text?, .tool_result?
        part
      end
    end

    private def document_part(document : Document) : UserContent | String
      document = Document.new(source(document.data), document.media_type, document.additional_params)
      if !document.data.kind.unknown? && @target.encodes(@model, Media.new(document))
        return UserContent.new(UserContent::Kind::Document, document: document)
      end
      if text = document_text(document)
        return UserContent.text(text)
      end
      DOCUMENT_UNSENDABLE
    end

    def assistant_image(image : Image) : AssistantContent
      image = normalize(image)
      if image.data.kind.unknown? || !@target.encodes(@model, Media.new(image, Place::Assistant))
        AssistantContent.text(IMAGE_UNSENDABLE)
      else
        AssistantContent.new(AssistantContent::Kind::Image, image: image)
      end
    end

    private def sends?(image : Image, place : Place) : Bool
      reads = case place
              in .user?        then @accepts.user_images?
              in .tool_result? then @accepts.tool_result_images?
              in .assistant?   then @accepts.assistant_images?
              end
      reads && !image.data.kind.unknown? && @target.encodes(@model, Media.new(image, place))
    end

    private def source(data : DocumentSourceKind) : DocumentSourceKind
      return data unless data.kind.raw?
      DocumentSourceKind.base64(Base64.strict_encode(data.bytes_value || Bytes.empty))
    end

    private def normalize(image : Image) : Image
      data = source(image.data)
      media = image.media_type
      if media.nil? && data.kind.base64?
        media = sniff(data.string_value || "")
      end
      normalized = Image.new(data, media, image.detail, image.additional_params)
      normalized.native = image.native
      normalized
    end

    private def sniff(data : String) : ImageMediaType?
      bytes = Base64.decode(data.chars.first(24).join)
      return ImageMediaType::PNG if bytes.size >= 4 && bytes[0, 4] == Bytes[0x89, 0x50, 0x4e, 0x47]
      return ImageMediaType::JPEG if bytes.size >= 3 && bytes[0, 3] == Bytes[0xff, 0xd8, 0xff]
      return ImageMediaType::GIF if bytes.size >= 4 && bytes[0, 4] == "GIF8".to_slice
      return ImageMediaType::WEBP if bytes.size >= 12 && bytes[0, 4] == "RIFF".to_slice && bytes[8, 4] == "WEBP".to_slice
      nil
    rescue ArgumentError
      nil
    end

    private def document_text(document : Document) : String?
      return document.data.string_value if document.data.kind.string?
      media = document.media_type
      if document.data.kind.base64? && media && !media.pdf?
        text = String.new(Base64.decode(document.data.string_value || ""))
        return text if text.valid_encoding?
      end
      nil
    rescue ArgumentError
      nil
    end

    private def result_images(content : Array(ToolResultContent), attached : Array(Image)) : Array(ToolResultContent)
      shaped = [] of ToolResultContent
      content.each do |part|
        unless image = part.image
          shaped << part
          next
        end
        image = normalize(image)
        if sends?(image, Place::ToolResult)
          shaped << ToolResultContent.new(ToolResultContent::Kind::Image, image: image)
          next
        end
        placeholder = if sends?(image, Place::User)
                        attached << image
                        TOOL_IMAGE_ATTACHED
                      else
                        TOOL_IMAGE_OMITTED
                      end
        shaped << ToolResultContent.text(placeholder) unless shaped.last?.try(&.text.try(&.text)) == placeholder
      end
      shaped
    end

    private def result_parts(content : Array(ToolResultContent), parts : Bool, error : Bool) : Array(ToolResultContent)
      if content.all? { |part| part.kind.text? && (part.text.try(&.text.strip.empty?) || false) }
        return [ToolResultContent.text(error ? "[tool error] #{NO_TOOL_OUTPUT}" : NO_TOOL_OUTPUT)]
      end
      return content if parts || content.count { |part| !part.kind.image? } < 2
      text = content.reject(&.kind.image?).map do |part|
        part.text.try(&.text) || part.json_value.try(&.to_json) || ""
      end.join('\n')
      [ToolResultContent.text(text)] + content.select(&.kind.image?)
    end
  end
end
