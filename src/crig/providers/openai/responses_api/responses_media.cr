module Crig::Providers::OpenAI
  # The exact input_image/input_file parts Responses carries. The replay target
  # reads the same conversion as the encoder, so policy cannot promise a shape
  # the request builder drops (pinned responses_api/mod.rs).
  module ResponsesMedia
    alias C = Crig::Completion

    def self.image(image : C::Image) : JSON::Any?
      source = image.data.string_value || return
      key = case image.data.kind
            in .url? then "image_url"
            in .base64?
              media = image.media_type || return
              source = "data:#{C::MimeType.image_to_mime_type(media)};base64,#{source}"
              "image_url"
            in .file_id?                  then "file_id"
            in .raw?, .string?, .unknown? then return
            end
      JSON::Any.new({"type" => JSON::Any.new("input_image"), key => JSON::Any.new(source), "detail" => JSON::Any.new(image.detail.try(&.to_s.downcase) || "auto")})
    end

    def self.document(document : C::Document) : JSON::Any?
      source = document.data.string_value || return
      fields = {"type" => JSON::Any.new("input_file")}
      case document.data.kind
      in .file_id? then fields["file_id"] = JSON::Any.new(source)
      in .url?     then fields["file_url"] = JSON::Any.new(source)
      in .base64?
        return unless document.media_type == C::DocumentMediaType::PDF
        fields["file_data"] = JSON::Any.new("data:application/pdf;base64,#{source}")
        fields["filename"] = JSON::Any.new("document.pdf")
      in .string?
        fields = {"type" => JSON::Any.new("input_text"), "text" => JSON::Any.new(source)}
      in .raw?, .unknown? then return
      end
      JSON::Any.new(fields)
    end
  end
end
