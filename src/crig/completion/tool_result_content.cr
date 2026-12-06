require "./stored_object"

module Crig
  module Completion
    struct ToolResultContent
      struct ParsedImagePayload
        include JSON::Serializable

        getter type : String
        getter data : String
        @[JSON::Field(key: "mimeType")]
        getter mime_type : String
      end

      struct ParsedHybridPart
        include JSON::Serializable

        getter type : String
        getter data : String?
        @[JSON::Field(key: "mimeType")]
        getter mime_type : String?
      end

      struct ParsedHybridPayload
        include JSON::Serializable

        getter response : JSON::Any?
        getter parts : Array(ParsedHybridPart)?
      end

      enum Kind
        Text
        Image
        Json
      end

      getter kind : Kind
      getter text : Text?
      getter image : Image?
      getter json_value : JSON::Any?

      def initialize(@kind : Kind, @text : Text? = nil, @image : Image? = nil, @json_value : JSON::Any? = nil)
      end

      def self.text(text : String) : self
        new(Kind::Text, text: Text.new(text))
      end

      def self.json(value : JSON::Any) : self
        new(Kind::Json, json_value: value)
      end

      def to_json(json : JSON::Builder) : Nil
        json.object do
          case @kind
          in .text?
            text = @text || raise MessageError.new("Tool-result text content is missing text")
            json.field "type", "text"
            text.write_fields(json)
          in .json?
            json.field "type", "json"
            json.field "value", @json_value
          in .image?
            image = @image || raise MessageError.new("Tool-result image content is missing image")
            json.field "type", "image"
            image.write_fields(json)
          end
        end
      end

      def self.new(pull : JSON::PullParser) : self
        object = StoredObject.new(pull, "Tool-result content must be a JSON object")
        type = object.string?("type") || raise MessageError.new("Tool-result content requires a type tag")
        case type
        when "text"
          object.required("text", String, "Tool-result text content requires text")
          new(Kind::Text, text: object.decode(Text))
        when "json"
          json(object.required("value", JSON::Any, "Tool-result JSON content requires value"))
        when "image"
          data = object.required("data", DocumentSourceKind, "Tool-result image content requires data")
          media_type = object.optional("media_type", String).try { |name| StoredMedia.parse(ImageMediaType, name) }
          detail = object.optional("detail", String).try { |name| ImageDetail.parse(name.capitalize) }
          new(Kind::Image, image: Image.new(data, media_type, detail))
        else
          raise MessageError.new("Unknown tool-result content type: #{type}")
        end
      end

      # The literal text when this block is exactly one plain text block: a text
      # block that carries a provider item is not plain, so it has no plain-text
      # view (upstream `ToolOutput::as_text`).
      def as_text? : String?
        case @kind
        in Kind::Text              then @text.try { |text| text.native.nil? ? text.text : nil }
        in Kind::Image, Kind::Json then nil
        end
      end

      def as_json? : JSON::Any?
        case @kind
        in Kind::Json              then @json_value
        in Kind::Text, Kind::Image then nil
        end
      end

      def self.image_base64(data : String, media_type : ImageMediaType? = nil, detail : ImageDetail? = nil) : self
        new(Kind::Image, image: Image.new(DocumentSourceKind.base64(data), media_type, detail))
      end

      def self.image_raw(data : Bytes, media_type : ImageMediaType? = nil, detail : ImageDetail? = nil) : self
        new(Kind::Image, image: Image.new(DocumentSourceKind.raw(data), media_type, detail))
      end

      def self.image_url(url : String, media_type : ImageMediaType? = nil, detail : ImageDetail? = nil) : self
        new(Kind::Image, image: Image.new(DocumentSourceKind.url(url), media_type, detail))
      end

      private def self.classify_tool_output(output : String) : Symbol
        parser = JSON::PullParser.new(output)
        has_parts = false
        has_response = false
        type = nil

        parser.read_begin_object
        until parser.kind.end_object?
          key = parser.read_object_key
          case key
          when "type"
            type = parser.read_string
          when "response"
            has_response = true
            parser.skip
          when "parts"
            has_parts = true
            parser.skip
          else
            parser.skip
          end
        end
        parser.read_end_object

        return :hybrid if has_parts || has_response
        return :image if type == "image"

        :text
      rescue JSON::ParseException
        :text
      end

      private def self.content_from_image_payload(data : String, mime_type : String) : self
        media_type = MimeType.image_from_mime_type(mime_type)
        if data.starts_with?("http://") || data.starts_with?("https://")
          image_url(data, media_type)
        else
          image_base64(data, media_type)
        end
      end

      # ameba:disable Metrics/CyclomaticComplexity
      def self.from_tool_output(output : String) : Crig::OneOrMany(self)
        case classify_tool_output(output)
        when :hybrid
          payload = ParsedHybridPayload.from_json(output)
          results = [] of self
          if response = payload.response
            results << text(response.to_json)
          end
          if parts = payload.parts
            parts.each do |part|
              next unless part.type == "image"
              data = part.data
              mime_type = part.mime_type
              next unless data && mime_type
              results << content_from_image_payload(data, mime_type)
            end
          end
          return Crig::OneOrMany(self).many(results) unless results.empty?
        when :image
          payload = ParsedImagePayload.from_json(output)
          return Crig::OneOrMany(self).one(content_from_image_payload(payload.data, payload.mime_type))
        end

        # If the output is a JSON-encoded string, unwrap it (matching upstream
        # serde_json::from_str behaviour where the tool output round-trips through
        # to_string / from_tool_output).
        if output.starts_with?('"') && output.ends_with?('"')
          begin
            parsed = JSON.parse(output)
            if parsed.is_a?(JSON::Any) && parsed.raw.is_a?(String)
              return Crig::OneOrMany(self).one(text(parsed.as_s))
            end
          rescue JSON::ParseException
          end
        end

        Crig::OneOrMany(self).one(text(output))
      end
    end
  end
end
