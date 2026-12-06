require "base64"

module Crig::Providers::Gemini::Wire
  # Native GenerateContent parts, rebuilt only after history adaptation.
  class GenerateContentParts
    alias C = Crig::Completion
    alias Ids = Crig::Providers::Internal::WireIds

    def self.text(value : String) : JSON::Any
      JSON.parse({"text" => value, "thought" => false}.to_json)
    end

    def self.media(value : C::Image | C::Audio | C::Video | C::Document, part = true) : JSON::Any
      mime = case value
             in C::Image    then value.media_type.try { |type| C::MimeType.image_to_mime_type(type) }
             in C::Audio    then value.media_type.try { |type| C::MimeType.audio_to_mime_type(type) }
             in C::Video    then value.media_type.try { |type| C::MimeType.video_to_mime_type(type) }
             in C::Document then value.media_type.try { |type| C::MimeType.document_to_mime_type(type) }
             end
      source = value.data
      data = source.string_value || ""
      data = Base64.strict_encode(data) if source.kind.string? && (value.is_a?(C::Audio) || value.is_a?(C::Video))
      fields = {} of String => JSON::Any
      if source.kind.url?
        fields["fileData"] = JSON.parse({"mimeType" => mime, "fileUri" => data}.to_json)
      elsif source.kind.base64? || source.kind.string?
        raise Crig::EncodeError.request("Gemini cannot receive media without its type") unless mime
        fields["inlineData"] = JSON.parse({"mimeType" => mime, "data" => data}.to_json)
      else
        raise Crig::EncodeError.request("Gemini cannot receive this media in its form")
      end
      fields["thought"] = JSON::Any.new(false) if part
      JSON::Any.new(fields)
    end

    def self.assistant(block : C::AssistantContent, target : GenerateContentReplayTarget, ids : Ids, model : String) : JSON::Any?
      replay = block.replay(target, ids)
      if replay.kind.item? && (item = replay.item)
        return native(item, model)
      end
      case block.kind
      in .text? then JSON.parse({"text" => block.text.try(&.text) || ""}.to_json)
      in .reasoning?
        reasoning = block.reasoning || return
        return if reasoning.redacted? || reasoning.text.strip.empty?
        JSON.parse({"thought" => true, "text" => reasoning.text}.to_json)
      in .tool_call?
        call = block.tool_call || return
        call_part(call, ids, model)
      in .image?  then media(block.image || raise C::MessageError.new("Missing image"))
      in .opaque? then block.opaque.try(&.item)
      end
    end

    private def self.native(item : JSON::Any, model : String) : JSON::Any
      item = item.clone
      if fields = item.as_h?
        unless GenerateContentReplayTarget.takes_ids?(model)
          fields["functionCall"]?.try(&.as_h?).try(&.delete("id"))
        end
        if signature = fields["thoughtSignature"]?.try(&.as_s?)
          fields.delete("thoughtSignature") unless base64?(signature)
        end
      end
      item
    end

    private def self.call_part(call : C::ToolCall, ids : Ids, model : String) : JSON::Any
      function = JSON.parse({"name" => call.function.name.to_s, "args" => call.function.arguments_value}.to_json).as_h
      function["id"] = JSON::Any.new(ids.spell(call.id)) if GenerateContentReplayTarget.takes_ids?(model)
      fields = {"functionCall" => JSON::Any.new(function)}
      fields["thoughtSignature"] = JSON::Any.new("skip_thought_signature_validator") if GenerateContentReplayTarget.major(model).try { |version| version >= 3 }
      JSON::Any.new(fields)
    end

    private def self.base64?(value : String) : Bool
      !value.empty? && value.bytesize % 4 == 0 && !value.rstrip('=').empty? && !!value.match(/\A[A-Za-z0-9+\/]+={0,2}\z/)
    end

    def self.user(part : C::UserContent, ids : Ids, with_ids : Bool) : JSON::Any
      case part.kind
      in .text? then text(part.text.try(&.text) || "")
      in .tool_result?
        result = part.tool_result || raise C::MessageError.new("Missing result")
        result_part(result, ids, with_ids)
      in .image? then media(part.image || raise C::MessageError.new("Missing image"))
      in .audio? then media(part.audio || raise C::MessageError.new("Missing audio"))
      in .video?
        video = part.video || raise C::MessageError.new("Missing video")
        video_part(video)
      in .document?
        document = part.document || raise C::MessageError.new("Missing document")
        document_part(document)
      end
    end

    private def self.result_part(result : C::ToolResult, ids : Ids, with_ids : Bool) : JSON::Any
      values = [] of JSON::Any
      images = [] of JSON::Any
      result.content.each do |entry|
        case entry.kind
        in .text?  then values << JSON::Any.new(entry.text.try(&.text) || "")
        in .json?  then values << (entry.json_value || JSON::Any.new(nil))
        in .image? then images << media(entry.image || raise(C::MessageError.new("Missing image")), false)
        end
      end
      fields = {"name" => JSON::Any.new(result.name.to_s)}
      fields["id"] = JSON::Any.new(ids.spell(result.call)) if with_ids
      fields["response"] = JSON::Any.new({(result.error? ? "error" : "result") => (values.size == 1 ? values[0] : JSON::Any.new(values))}) unless values.empty?
      fields["parts"] = JSON::Any.new(images) unless images.empty?
      JSON::Any.new({"functionResponse" => JSON::Any.new(fields), "thought" => JSON::Any.new(false)})
    end

    private def self.video_part(video : C::Video) : JSON::Any
      fields = media(video).as_h
      fields.merge!(video.additional_params.try(&.as_h?) || {} of String => JSON::Any)
      JSON::Any.new(fields)
    end

    private def self.document_part(document : C::Document) : JSON::Any
      if document.media_type && document.media_type != C::DocumentMediaType::PDF && document.data.kind.string?
        text(document.data.string_value || "")
      else
        media(document)
      end
    end
  end
end
