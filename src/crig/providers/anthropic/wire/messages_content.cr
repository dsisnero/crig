require "base64"

module Crig::Providers::Anthropic::Wire
  # Native content conversion shared by Messages' encoder and replay policy.
  class MessagesContent
    alias C = Crig::Completion
    alias Ids = Crig::Providers::Internal::WireIds

    def self.text(value : String) : JSON::Any
      JSON.parse({"type" => "text", "text" => value}.to_json)
    end

    def self.assistant(block : C::AssistantContent, target : MessagesReplayTarget, ids : Ids) : JSON::Any?
      if opaque = block.opaque
        return opaque.kind == "container" ? nil : opaque.item
      end
      replay = block.replay(target, ids)
      return replay.item if replay.kind.item?
      case block.kind
      in .text? then text(block.text.try(&.text) || "")
      in .reasoning?
        reasoning = block.reasoning || return
        return if reasoning.redacted? || reasoning.text.strip.empty?
        text(reasoning.text)
      in .tool_call?
        call = block.tool_call || return
        part = JSON.parse({"type" => "tool_use", "id" => ids.spell(call.id), "name" => call.function.name.to_s, "input" => call.function.arguments_value}.to_json).as_h
        part.merge!(replay.identity)
        JSON::Any.new(part)
      in .image?  then text(C::History::ASSISTANT_IMAGE_OMITTED)
      in .opaque? then nil
      end
    end

    def self.image_source(image : C::Image) : JSON::Any?
      source = image.data
      case source.kind
      in .base64?
        type = image.media_type
        return unless type && {C::ImageMediaType::JPEG, C::ImageMediaType::PNG, C::ImageMediaType::GIF, C::ImageMediaType::WEBP}.includes?(type)
        JSON.parse({"type" => "base64", "media_type" => C::MimeType.image_to_mime_type(type), "data" => (source.string_value || "")}.to_json)
      in .url?                      then JSON.parse({"type" => "url", "url" => (source.string_value || "")}.to_json)
      in .file_id?                  then JSON.parse({"type" => "file", "file_id" => (source.string_value || "")}.to_json)
      in .raw?, .string?, .unknown? then nil
      end
    end

    def self.document_source(document : C::Document) : JSON::Any?
      source = document.data
      pdf = document.media_type == C::DocumentMediaType::PDF
      case source.kind
      in .file_id? then JSON.parse({"type" => "file", "file_id" => (source.string_value || "")}.to_json)
      in .url?
        return unless pdf || document.media_type.nil?
        JSON.parse({"type" => "url", "url" => (source.string_value || "")}.to_json)
      in .base64?, .string?
        if pdf
          JSON.parse({"type" => "base64", "media_type" => "application/pdf", "data" => (source.string_value || "")}.to_json)
        else
          data = source_text(document) || return
          JSON.parse({"type" => "text", "media_type" => "text/plain", "data" => data}.to_json)
        end
      in .raw?, .unknown? then nil
      end
    rescue ArgumentError
      nil
    end

    private def self.source_text(document : C::Document) : String?
      data = document.data.string_value || ""
      return data unless document.data.kind.base64?
      return unless document.media_type
      data = String.new(Base64.decode(data))
      data.valid_encoding? ? data : nil
    end

    def self.user(part : C::UserContent, ids : Ids) : JSON::Any?
      case part.kind
      in .text?
        value = part.text.try(&.text) || ""
        value.strip.empty? ? nil : text(value)
      in .image?          then image(part.image || raise unsendable)
      in .document?       then document(part.document || raise unsendable)
      in .audio?, .video? then raise unsendable
      in .tool_result?
        result = part.tool_result || raise unsendable
        content = result.content.map do |entry|
          case entry.kind
          in .text?  then text(entry.text.try(&.text) || "")
          in .json?  then text(entry.json_value.to_json)
          in .image? then image(entry.image || raise unsendable)
          end
        end
        fields = JSON.parse({"type" => "tool_result", "tool_use_id" => ids.spell(result.call), "content" => content}.to_json).as_h
        fields["is_error"] = JSON::Any.new(true) if result.error?
        JSON::Any.new(fields)
      end
    end

    private def self.image(value : C::Image) : JSON::Any
      source = image_source(value) || raise unsendable
      JSON::Any.new({"type" => JSON::Any.new("image"), "source" => source})
    end

    private def self.document(value : C::Document) : JSON::Any
      fields = {"type" => JSON::Any.new("document"), "source" => document_source(value) || raise unsendable}
      params = value.additional_params.try(&.as_h?)
      %w[title context].each do |key|
        if text = params.try(&.[key]?).try(&.as_s?)
          fields[key] = JSON::Any.new(text)
        end
      end
      if citations = params.try(&.["citations"]?)
        enabled = citations.as_h?.try(&.["enabled"]?).try(&.as_bool?)
        raise Crig::EncodeError.request("Document `additional_params.citations` must be `{\"enabled\": bool}`") if enabled.nil?
        fields["citations"] = JSON.parse({"enabled" => enabled}.to_json)
      end
      JSON::Any.new(fields)
    end

    private def self.unsendable : Crig::EncodeError
      Crig::EncodeError.request("Anthropic cannot receive this media in its form")
    end
  end
end
