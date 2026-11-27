module Crig
  module Completion
    struct Image
      @[JSON::Field(emit_null: false)]
      property native : Native? = nil

      getter data : DocumentSourceKind
      getter media_type : ImageMediaType?
      getter detail : ImageDetail?
      getter additional_params : JSON::Any?

      def initialize(
        @data : DocumentSourceKind,
        @media_type : ImageMediaType? = nil,
        @detail : ImageDetail? = nil,
        additional_params : JSON::Any? = nil,
      )
        @additional_params = AdditionalParams.normalize(additional_params)
      end

      def try_into_url : String
        case @data.kind
        in .url?
          @data.string_value || raise MessageError.new("URL image content is missing a string value")
        in .base64?
          media_type = @media_type || raise MessageError.new("A media type is required to create a valid base64-encoded image URL")
          "data:#{MimeType.image_to_mime_type(media_type)};base64,#{@data.string_value}"
        in .raw?, .string?, .file_id?, .unknown?
          raise MessageError.new("Tried to convert unknown type to a URL: #{@data}")
        end
      end

      def self.url(url : String, media_type : ImageMediaType? = nil, detail : ImageDetail? = nil, additional_params : JSON::Any? = nil) : self
        new(DocumentSourceKind.url(url), media_type, detail, additional_params)
      end

      def self.base64(data : String, media_type : ImageMediaType? = nil, detail : ImageDetail? = nil, additional_params : JSON::Any? = nil) : self
        new(DocumentSourceKind.base64(data), media_type, detail, additional_params)
      end

      def self.raw(data : Bytes, media_type : ImageMediaType? = nil, detail : ImageDetail? = nil, additional_params : JSON::Any? = nil) : self
        new(DocumentSourceKind.raw(data), media_type, detail, additional_params)
      end

      def self.string(data : String, media_type : ImageMediaType? = nil, detail : ImageDetail? = nil, additional_params : JSON::Any? = nil) : self
        new(DocumentSourceKind.string(data), media_type, detail, additional_params)
      end

      def to_json(json : JSON::Builder) : Nil
        json.object { write_fields(json) }
      end

      def self.new(pull : JSON::PullParser) : self
        object = JSON::Any.new(pull).as_h
        data = object["data"]? || raise MessageError.new("Image requires data")
        media_type = object["media_type"]?.try(&.as_s?).try { |name| StoredMedia.parse(ImageMediaType, name) }
        detail = object["detail"]?.try(&.as_s?).try { |name| ImageDetail.parse(name.capitalize) }
        image = new(DocumentSourceKind.from_json(data.to_json), media_type, detail, object["additional_params"]?)
        image.native = object["native"]?.try { |value| Native.lenient(value) }
        image
      end

      # This part's fields, for a document that tags them with its own `type`.
      def write_fields(json : JSON::Builder) : Nil
        if native = @native
          json.field "native", native
        end
        json.field "data", @data
        if media_type = @media_type
          json.field "media_type", StoredMedia.stored(media_type)
        end
        if detail = @detail
          json.field "detail", detail.to_s.downcase
        end
        if params = @additional_params
          json.field "additional_params", params
        end
      end
    end
  end
end
