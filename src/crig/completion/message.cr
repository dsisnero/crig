require "./message/message"
require "./assistant_content"
require "./image"
require "./reasoning"
require "./reasoning_content"
require "./tool_call"
require "./provider_call_id"
require "./tool_function"
require "./text"
require "./stored_media"

module Crig
  module Completion
    # The response error a provider that reported success while returning
    # nothing gets (upstream `completion::message::EMPTY_RESPONSE_ERROR`).
    EMPTY_RESPONSE_ERROR = "Response contained no message or tool call (empty)"

    class MessageError < Exception
    end

    module AdditionalParams
      def self.normalize(value : JSON::Any?) : JSON::Any?
        return unless value
        return if value.raw.nil?

        object = value.as_h? || raise MessageError.new("additional_params must be a JSON object")
        object.empty? ? nil : value
      end

      # Deep-merge `incoming` into `existing` (upstream #2538
      # `AdditionalParams::merge`): arrays concatenate (streamed citation and
      # logprob deltas), objects merge recursively, and a scalar takes the
      # incoming value. Either side may be absent, which yields the other.
      def self.merge(existing : JSON::Any?, incoming : JSON::Any?) : JSON::Any?
        added = normalize(incoming)
        return added unless current = normalize(existing)
        return current unless added

        merge_objects(current, added)
      end

      private def self.merge_objects(existing : JSON::Any, incoming : JSON::Any) : JSON::Any
        fields = existing.as_h.dup
        incoming.as_h.each do |key, value|
          if current = fields[key]?
            fields[key] = merge_value(current, value)
          else
            fields[key] = value
          end
        end
        JSON::Any.new(fields)
      end

      private def self.merge_value(existing : JSON::Any, incoming : JSON::Any) : JSON::Any
        if existing.as_h? && incoming.as_h?
          merge_objects(existing, incoming)
        elsif (left = existing.as_a?) && (right = incoming.as_a?)
          JSON::Any.new(left + right)
        else
          incoming
        end
      end
    end

    module ConvertMessage
      abstract def convert_from_message(message : Message)
    end

    struct DocumentSourceKind
      enum Kind
        Url
        Base64
        Raw
        String
        FileId
        Unknown
      end

      getter kind : Kind
      getter string_value : String?
      getter bytes_value : Bytes?

      def initialize(@kind : Kind, @string_value : String? = nil, @bytes_value : Bytes? = nil)
      end

      def self.url(url : String) : self
        new(Kind::Url, string_value: url)
      end

      def self.base64(value : String) : self
        new(Kind::Base64, string_value: value)
      end

      def self.raw(bytes : Bytes) : self
        new(Kind::Raw, bytes_value: bytes)
      end

      def self.string(input : String) : self
        new(Kind::String, string_value: input)
      end

      def self.file_id(file_id : String) : self
        new(Kind::FileId, string_value: file_id)
      end

      def self.unknown : self
        new(Kind::Unknown)
      end

      def try_into_inner : String?
        if @kind.url? || @kind.base64? || @kind.string? || @kind.file_id?
          @string_value
        end
      end

      def to_s(io : IO) : Nil
        case @kind
        in .url?, .base64?, .string?, .file_id?
          io << @string_value
        in .raw?
          io << "<binary data>"
        in .unknown?
          io << "<unknown>"
        end
      end

      def to_json(json : JSON::Builder) : Nil
        json.object do
          case @kind
          in .url?
            json.field "type", "url"
            json.field "value", @string_value
          in .base64?
            json.field "type", "base64"
            json.field "value", @string_value
          in .raw?
            json.field "type", "raw"
            json.field "value", @bytes_value.try(&.to_a)
          in .string?
            json.field "type", "string"
            json.field "value", @string_value
          in .file_id?
            # Upstream derives camelCase for this enum's variants.
            json.field "type", "fileId"
            json.field "value", @string_value
          in .unknown?
            json.field "type", "unknown"
          end
        end
      end

      # ameba:disable Metrics/CyclomaticComplexity
      def self.new(pull : JSON::PullParser)
        type = nil
        string_value = nil
        bytes_value = nil

        pull.read_begin_object
        until pull.kind.end_object?
          key = pull.read_object_key
          case key
          when "type"
            type = pull.read_string
          when "value"
            case type
            when "raw"
              values = [] of UInt8
              pull.read_begin_array
              until pull.kind.end_array?
                values << pull.read_int.to_u8
              end
              pull.read_end_array
              bytes_value = Bytes.new(values.size) { |index| values[index] }
            else
              string_value = pull.read_string
            end
          else
            pull.skip
          end
        end
        pull.read_end_object

        case type
        when "url"    then url(string_value || "")
        when "base64" then base64(string_value || "")
        when "raw"    then raw(bytes_value || Bytes.empty)
        when "string" then string(string_value || "")
          # Upstream names this one in camelCase; the port wrote `file_id` before
          # it matched, and a document stored then still loads.
        when "fileId", "file_id" then file_id(string_value || "")
        else
          unknown
        end
      end
      # ameba:enable Metrics/CyclomaticComplexity
    end

    enum ImageMediaType
      JPEG
      PNG
      GIF
      WEBP
      HEIC
      HEIF
      SVG
    end

    enum DocumentMediaType
      PDF
      TXT
      RTF
      HTML
      CSS
      MARKDOWN
      CSV
      XML
      Javascript
      Python

      def code? : Bool
        javascript? || python?
      end

      # ameba:disable Naming/PredicateName
      def is_code : Bool
        code?
      end
      # ameba:enable Naming/PredicateName
    end

    enum AudioMediaType
      WAV
      MP3
      AIFF
      AAC
      OGG
      FLAC
      M4A
      PCM16
      PCM24
    end

    enum VideoMediaType
      AVI
      MP4
      MPEG
      MOV
      WEBM
    end

    enum ContentFormat
      Base64
      String
      Url
    end

    struct MediaType
      enum Kind
        Image
        Audio
        Document
        Video
      end

      getter kind : Kind
      getter image : ImageMediaType?
      getter audio : AudioMediaType?
      getter document : DocumentMediaType?
      getter video : VideoMediaType?

      def initialize(@kind : Kind, @image : ImageMediaType? = nil, @audio : AudioMediaType? = nil, @document : DocumentMediaType? = nil, @video : VideoMediaType? = nil)
      end

      def self.image(media_type : ImageMediaType) : self
        new(Kind::Image, image: media_type)
      end

      def self.audio(media_type : AudioMediaType) : self
        new(Kind::Audio, audio: media_type)
      end

      def self.document(media_type : DocumentMediaType) : self
        new(Kind::Document, document: media_type)
      end

      def self.video(media_type : VideoMediaType) : self
        new(Kind::Video, video: media_type)
      end

      # Upstream's helper enum is externally tagged, so the kind is the object's
      # only key and the stored media type its value: `{"Image":"png"}`.
      def to_json(json : JSON::Builder) : Nil
        case @kind
        in .image?
          write_kind(json, "Image", @image)
        in .audio?
          write_kind(json, "Audio", @audio)
        in .document?
          write_kind(json, "Document", @document)
        in .video?
          write_kind(json, "Video", @video)
        end
      end

      private def write_kind(
        json : JSON::Builder,
        kind : String,
        media : (ImageMediaType | AudioMediaType | VideoMediaType | DocumentMediaType)?,
      ) : Nil
        return unless media

        json.object do
          json.field(kind) { json.string(StoredMedia.stored(media)) }
        end
      end

      def self.new(pull : JSON::PullParser)
        object = JSON::Any.new(pull).as_h? ||
                 raise MessageError.new("A media type must be a JSON object")

        object.each do |kind, stored|
          name = stored.as_s? || raise MessageError.new("A media type states no name")
          case kind
          when "Image"
            return image(stored_media(ImageMediaType, name, "image"))
          when "Audio"
            return audio(stored_media(AudioMediaType, name, "audio"))
          when "Document"
            return document(stored_media(DocumentMediaType, name, "document"))
          when "Video"
            return video(stored_media(VideoMediaType, name, "video"))
          else
            raise MessageError.new("Unknown media type kind: #{kind}")
          end
        end
        raise MessageError.new("A media type names no kind")
      end

      private def self.stored_media(type : T.class, name : String, kind : String) : T forall T
        StoredMedia.parse(type, name) ||
          raise MessageError.new("Unknown #{kind} media type: #{name}")
      end
      # ameba:enable Metrics/CyclomaticComplexity
    end

    enum ImageDetail
      Low
      High
      Auto

      def self.parse?(value : String) : self?
        return Low if value.downcase == "low"
        return High if value.downcase == "high"
        Auto if value.downcase == "auto"
      end
    end

    module MimeType
      def self.from_mime_type(mime_type : String) : MediaType?
        image_from_mime_type(mime_type).try { |type| MediaType.image(type) } ||
          document_from_mime_type(mime_type).try { |type| MediaType.document(type) } ||
          audio_from_mime_type(mime_type).try { |type| MediaType.audio(type) } ||
          video_from_mime_type(mime_type).try { |type| MediaType.video(type) }
      end

      def self.to_mime_type(media_type : MediaType) : String
        case media_type.kind
        in .image?
          image_to_mime_type(media_type.image.as(ImageMediaType))
        in .audio?
          audio_to_mime_type(media_type.audio.as(AudioMediaType))
        in .document?
          document_to_mime_type(media_type.document.as(DocumentMediaType))
        in .video?
          video_to_mime_type(media_type.video.as(VideoMediaType))
        end
      end

      def self.image_from_mime_type(mime_type : String) : ImageMediaType?
        case mime_type
        when "image/jpeg"    then ImageMediaType::JPEG
        when "image/png"     then ImageMediaType::PNG
        when "image/gif"     then ImageMediaType::GIF
        when "image/webp"    then ImageMediaType::WEBP
        when "image/heic"    then ImageMediaType::HEIC
        when "image/heif"    then ImageMediaType::HEIF
        when "image/svg+xml" then ImageMediaType::SVG
        end
      end

      def self.image_to_mime_type(media_type : ImageMediaType) : String
        case media_type
        in .jpeg? then "image/jpeg"
        in .png?  then "image/png"
        in .gif?  then "image/gif"
        in .webp? then "image/webp"
        in .heic? then "image/heic"
        in .heif? then "image/heif"
        in .svg?  then "image/svg+xml"
        end
      end

      def self.document_from_mime_type(mime_type : String) : DocumentMediaType?
        case mime_type
        when "application/pdf"                               then DocumentMediaType::PDF
        when "text/plain"                                    then DocumentMediaType::TXT
        when "text/rtf"                                      then DocumentMediaType::RTF
        when "text/html"                                     then DocumentMediaType::HTML
        when "text/css"                                      then DocumentMediaType::CSS
        when "text/md", "text/markdown"                      then DocumentMediaType::MARKDOWN
        when "text/csv"                                      then DocumentMediaType::CSV
        when "text/xml"                                      then DocumentMediaType::XML
        when "application/x-javascript", "text/x-javascript" then DocumentMediaType::Javascript
        when "application/x-python", "text/x-python"         then DocumentMediaType::Python
        end
      end

      def self.document_to_mime_type(media_type : DocumentMediaType) : String
        case media_type
        in .pdf?        then "application/pdf"
        in .txt?        then "text/plain"
        in .rtf?        then "text/rtf"
        in .html?       then "text/html"
        in .css?        then "text/css"
        in .markdown?   then "text/markdown"
        in .csv?        then "text/csv"
        in .xml?        then "text/xml"
        in .javascript? then "application/x-javascript"
        in .python?     then "application/x-python"
        end
      end

      def self.audio_from_mime_type(mime_type : String) : AudioMediaType?
        case mime_type
        when "audio/wav"   then AudioMediaType::WAV
        when "audio/mp3"   then AudioMediaType::MP3
        when "audio/aiff"  then AudioMediaType::AIFF
        when "audio/aac"   then AudioMediaType::AAC
        when "audio/ogg"   then AudioMediaType::OGG
        when "audio/flac"  then AudioMediaType::FLAC
        when "audio/m4a"   then AudioMediaType::M4A
        when "audio/pcm16" then AudioMediaType::PCM16
        when "audio/pcm24" then AudioMediaType::PCM24
        end
      end

      def self.audio_to_mime_type(media_type : AudioMediaType) : String
        case media_type
        in .wav?   then "audio/wav"
        in .mp3?   then "audio/mp3"
        in .aiff?  then "audio/aiff"
        in .aac?   then "audio/aac"
        in .ogg?   then "audio/ogg"
        in .flac?  then "audio/flac"
        in .m4_a?  then "audio/m4a"
        in .pcm16? then "audio/pcm16"
        in .pcm24? then "audio/pcm24"
        end
      end

      def self.video_from_mime_type(mime_type : String) : VideoMediaType?
        case mime_type
        when "video/avi"  then VideoMediaType::AVI
        when "video/mp4"  then VideoMediaType::MP4
        when "video/mpeg" then VideoMediaType::MPEG
        when "video/mov"  then VideoMediaType::MOV
        when "video/webm" then VideoMediaType::WEBM
        end
      end

      def self.video_to_mime_type(media_type : VideoMediaType) : String
        case media_type
        in .avi?  then "video/avi"
        in .mp4?  then "video/mp4"
        in .mpeg? then "video/mpeg"
        in .mov?  then "video/mov"
        in .webm? then "video/webm"
        end
      end
    end

    struct Audio
      getter data : DocumentSourceKind
      getter media_type : AudioMediaType?
      getter additional_params : JSON::Any?

      def initialize(@data : DocumentSourceKind, @media_type : AudioMediaType? = nil, additional_params : JSON::Any? = nil)
        @additional_params = AdditionalParams.normalize(additional_params)
      end

      def self.url(url : String, media_type : AudioMediaType? = nil, additional_params : JSON::Any? = nil) : self
        new(DocumentSourceKind.url(url), media_type, additional_params)
      end

      def self.base64(data : String, media_type : AudioMediaType? = nil, additional_params : JSON::Any? = nil) : self
        new(DocumentSourceKind.base64(data), media_type, additional_params)
      end

      def self.raw(data : Bytes, media_type : AudioMediaType? = nil, additional_params : JSON::Any? = nil) : self
        new(DocumentSourceKind.raw(data), media_type, additional_params)
      end

      def self.string(data : String, media_type : AudioMediaType? = nil, additional_params : JSON::Any? = nil) : self
        new(DocumentSourceKind.string(data), media_type, additional_params)
      end

      # This part's fields, for a document that tags them with its own `type`.
      def write_fields(json : JSON::Builder) : Nil
        json.field "data", @data
        if media_type = @media_type
          json.field "media_type", StoredMedia.stored(media_type)
        end
        if params = @additional_params
          json.field "additional_params", params
        end
      end
    end

    struct Video
      getter data : DocumentSourceKind
      getter media_type : VideoMediaType?
      getter additional_params : JSON::Any?

      def initialize(@data : DocumentSourceKind, @media_type : VideoMediaType? = nil, additional_params : JSON::Any? = nil)
        @additional_params = AdditionalParams.normalize(additional_params)
      end

      def self.url(url : String, media_type : VideoMediaType? = nil, additional_params : JSON::Any? = nil) : self
        new(DocumentSourceKind.url(url), media_type, additional_params)
      end

      def self.base64(data : String, media_type : VideoMediaType? = nil, additional_params : JSON::Any? = nil) : self
        new(DocumentSourceKind.base64(data), media_type, additional_params)
      end

      def self.raw(data : Bytes, media_type : VideoMediaType? = nil, additional_params : JSON::Any? = nil) : self
        new(DocumentSourceKind.raw(data), media_type, additional_params)
      end

      def self.string(data : String, media_type : VideoMediaType? = nil, additional_params : JSON::Any? = nil) : self
        new(DocumentSourceKind.string(data), media_type, additional_params)
      end

      # This part's fields, for a document that tags them with its own `type`.
      def write_fields(json : JSON::Builder) : Nil
        json.field "data", @data
        if media_type = @media_type
          json.field "media_type", StoredMedia.stored(media_type)
        end
        if params = @additional_params
          json.field "additional_params", params
        end
      end
    end

    struct Document
      getter data : DocumentSourceKind
      getter media_type : DocumentMediaType?
      getter additional_params : JSON::Any?

      def initialize(@data : DocumentSourceKind, @media_type : DocumentMediaType? = nil, additional_params : JSON::Any? = nil)
        @additional_params = AdditionalParams.normalize(additional_params)
      end

      def self.url(url : String, media_type : DocumentMediaType? = nil, additional_params : JSON::Any? = nil) : self
        new(DocumentSourceKind.url(url), media_type, additional_params)
      end

      def self.base64(data : String, media_type : DocumentMediaType? = nil, additional_params : JSON::Any? = nil) : self
        new(DocumentSourceKind.base64(data), media_type, additional_params)
      end

      def self.raw(data : Bytes, media_type : DocumentMediaType? = nil, additional_params : JSON::Any? = nil) : self
        new(DocumentSourceKind.raw(data), media_type, additional_params)
      end

      def self.string(data : String, media_type : DocumentMediaType? = nil, additional_params : JSON::Any? = nil) : self
        new(DocumentSourceKind.string(data), media_type, additional_params)
      end

      # This part's fields, for a document that tags them with its own `type`.
      def write_fields(json : JSON::Builder) : Nil
        json.field "data", @data
        if media_type = @media_type
          json.field "media_type", StoredMedia.stored(media_type)
        end
        if params = @additional_params
          json.field "additional_params", params
        end
      end
    end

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

      def self.text(text : String, additional_params : JSON::Any? = nil) : self
        new(Kind::Text, text: Text.new(text, additional_params))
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
        value = JSON::Any.new(pull)
        object = value.as_h? || raise MessageError.new("Tool-result content must be a JSON object")
        type = object["type"]?.try(&.as_s?) || raise MessageError.new("Tool-result content requires a type tag")
        case type
        when "text"
          content_text = object["text"]?.try(&.as_s?) || raise MessageError.new("Tool-result text content requires text")
          text(content_text, object["additional_params"]?)
        when "json"
          json(object["value"]? || raise MessageError.new("Tool-result JSON content requires value"))
        when "image"
          data = object["data"]? || raise MessageError.new("Tool-result image content requires data")
          media_type = object["media_type"]?.try(&.as_s?).try { |name| StoredMedia.parse(ImageMediaType, name) }
          detail = object["detail"]?.try(&.as_s?).try { |name| ImageDetail.parse(name.capitalize) }
          new(Kind::Image, image: Image.new(DocumentSourceKind.from_json(data.to_json), media_type, detail, object["additional_params"]?))
        else
          raise MessageError.new("Unknown tool-result content type: #{type}")
        end
      end

      def as_text? : String?
        case @kind
        in Kind::Text              then @text.try(&.text)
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

    struct ToolResult
      getter call : String
      getter provider : ProviderCallId?
      getter name : String
      getter content : Array(ToolResultContent)

      def initialize(call : String, name : String, @content : Array(ToolResultContent), @provider : ProviderCallId? = nil)
        @call = call.empty? ? Crig.generate_id : call
        # A result names the call it answers, so its name is a tool name and is
        # never empty (upstream `ToolResult.name` is a `ToolName`).
        @name = ToolName.new(name).to_s
      end

      # Compatibility constructor for the pre-v0.42 public shape. New code
      # must use the explicit call, name, ordered-content form above.
      def initialize(id : String, content : Crig::OneOrMany(ToolResultContent), call_id : String? = nil)
        initialize(id, id, content.to_a, call_id ? ProviderCallId.new(call_id) : nil)
      end

      def id : String
        @call
      end

      def call_id : String?
        @provider.try(&.call_id)
      end

      def wire_call_id : String
        @provider.try(&.call_id) || @call
      end

      def to_json(json : JSON::Builder) : Nil
        json.object { write_fields(json) }
      end

      # The result's fields, for a document that tags them with its own `type`.
      def write_fields(json : JSON::Builder) : Nil
        json.field "call", @call
        if provider = @provider
          json.field "provider", provider
        end
        json.field "name", @name
        json.field "content" do
          json.array { @content.each(&.to_json(json)) }
        end
      end

      def self.new(pull : JSON::PullParser) : self
        value = JSON::Any.new(pull)
        object = value.as_h? || raise MessageError.new("Tool result must be a JSON object")
        call = object["call"]?.try(&.as_s?) || raise MessageError.new("Tool result requires call")
        name = object["name"]?.try(&.as_s?) || raise MessageError.new("Tool result requires name")
        content = object["content"]?.try(&.as_a?).try { |items| items.map { |item| ToolResultContent.from_json(item.to_json) } } || raise MessageError.new("Tool result requires content")
        provider = object["provider"]?.try { |provider_value| ProviderCallId.from_json(provider_value.to_json) }
        new(call, name, content, provider)
      end
    end

    struct UserContent
      enum Kind
        Text
        ToolResult
        Image
        Audio
        Video
        Document
      end

      getter kind : Kind
      getter text : Text?
      getter tool_result : ToolResult?
      getter image : Image?
      getter audio : Audio?
      getter video : Video?
      getter document : Document?

      def initialize(
        @kind : Kind,
        @text : Text? = nil,
        @tool_result : ToolResult? = nil,
        @image : Image? = nil,
        @audio : Audio? = nil,
        @video : Video? = nil,
        @document : Document? = nil,
      )
      end

      def self.text(text : String) : self
        new(Kind::Text, text: Text.new(text))
      end

      def self.tool_result(id : String, content : Crig::OneOrMany(ToolResultContent)) : self
        new(Kind::ToolResult, tool_result: ToolResult.new(id, content))
      end

      def self.tool_result(id : String, text : String) : self
        tool_result(id, OneOrMany(ToolResultContent).one(ToolResultContent.text(text)))
      end

      def self.tool_result_with_call_id(id : String, call_id : String, content : Crig::OneOrMany(ToolResultContent)) : self
        new(Kind::ToolResult, tool_result: ToolResult.new(id, content, call_id))
      end

      def self.tool_result_with_call_id(id : String, call_id : String, text : String) : self
        tool_result_with_call_id(id, call_id, OneOrMany(ToolResultContent).one(ToolResultContent.text(text)))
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

      # User audio from base64-encoded data (upstream `audio_base64`, #2685: the
      # constructor names the encoding it takes).
      def self.audio_base64(data : String, media_type : AudioMediaType? = nil) : self
        new(Kind::Audio, audio: Audio.new(DocumentSourceKind.base64(data), media_type))
      end

      def self.audio_raw(data : Bytes, media_type : AudioMediaType? = nil) : self
        new(Kind::Audio, audio: Audio.new(DocumentSourceKind.raw(data), media_type))
      end

      def self.audio_url(url : String, media_type : AudioMediaType? = nil) : self
        new(Kind::Audio, audio: Audio.new(DocumentSourceKind.url(url), media_type))
      end

      def self.video_base64(data : String, media_type : VideoMediaType? = nil) : self
        new(Kind::Video, video: Video.new(DocumentSourceKind.base64(data), media_type))
      end

      def self.video_raw(data : Bytes, media_type : VideoMediaType? = nil) : self
        new(Kind::Video, video: Video.new(DocumentSourceKind.raw(data), media_type))
      end

      def self.video_url(url : String, media_type : VideoMediaType? = nil) : self
        new(Kind::Video, video: Video.new(DocumentSourceKind.url(url), media_type))
      end

      # User document content from text (upstream `document_text`, #2685).
      def self.document_text(data : String, media_type : DocumentMediaType? = nil) : self
        new(Kind::Document, document: Document.new(DocumentSourceKind.string(data), media_type))
      end

      # User document content from base64-encoded data (upstream
      # `document_base64`, which #2685 added beside the text form).
      def self.document_base64(data : String, media_type : DocumentMediaType? = nil) : self
        new(Kind::Document, document: Document.new(DocumentSourceKind.base64(data), media_type))
      end

      def self.document_file_id(file_id : String) : self
        new(Kind::Document, document: Document.new(DocumentSourceKind.file_id(file_id), nil))
      end

      def self.document_raw(data : Bytes, media_type : DocumentMediaType? = nil) : self
        new(Kind::Document, document: Document.new(DocumentSourceKind.raw(data), media_type))
      end

      def self.document_url(url : String, media_type : DocumentMediaType? = nil) : self
        new(Kind::Document, document: Document.new(DocumentSourceKind.url(url), media_type))
      end

      # A user part as the v0.43 shape stores it (upstream
      # `completion::message::UserContent`, `#[serde(tag = "type", rename_all =
      # "lowercase")]`): the variant name is the `type` tag — `text`,
      # `toolresult`, `image`, `audio`, `video`, `document` — and the part's own
      # fields ride beside it.
      def to_json(json : JSON::Builder) : Nil
        json.object do
          case @kind
          in .text?
            json.field "type", "text"
            (@text || raise MessageError.new("User text content is missing text")).write_fields(json)
          in .tool_result?
            json.field "type", "toolresult"
            (@tool_result || raise MessageError.new("User tool result content is missing its result")).write_fields(json)
          in .image?
            json.field "type", "image"
            (@image || raise MessageError.new("User image content is missing image")).write_fields(json)
          in .audio?
            json.field "type", "audio"
            (@audio || raise MessageError.new("User audio content is missing audio")).write_fields(json)
          in .video?
            json.field "type", "video"
            (@video || raise MessageError.new("User video content is missing video")).write_fields(json)
          in .document?
            json.field "type", "document"
            (@document || raise MessageError.new("User document content is missing document")).write_fields(json)
          end
        end
      end

      # A user part a host stored, in the shape `to_json` writes.
      def self.new(pull : JSON::PullParser)
        value = JSON::Any.new(pull)
        object = value.as_h? || raise MessageError.new("User content must be a JSON object")
        type = object["type"]?.try(&.as_s?) || raise MessageError.new("User content requires a type tag")

        case type
        when "text"
          new(Kind::Text, text: Text.from_json(value.to_json))
        when "toolresult"
          new(Kind::ToolResult, tool_result: ToolResult.from_json(value.to_json))
        when "image"
          new(Kind::Image, image: Image.new(
            user_data_source(object),
            object["media_type"]?.try(&.as_s?).try { |name| StoredMedia.parse(ImageMediaType, name) },
            object["detail"]?.try(&.as_s?).try { |name| ImageDetail.parse(name.capitalize) },
            object["additional_params"]?,
          ))
        when "audio"
          new(Kind::Audio, audio: Audio.new(
            user_data_source(object),
            object["media_type"]?.try(&.as_s?).try { |name| StoredMedia.parse(AudioMediaType, name) },
            object["additional_params"]?,
          ))
        when "video"
          new(Kind::Video, video: Video.new(
            user_data_source(object),
            object["media_type"]?.try(&.as_s?).try { |name| StoredMedia.parse(VideoMediaType, name) },
            object["additional_params"]?,
          ))
        when "document"
          new(Kind::Document, document: Document.new(
            user_data_source(object),
            object["media_type"]?.try(&.as_s?).try { |name| StoredMedia.parse(DocumentMediaType, name) },
            object["additional_params"]?,
          ))
        else
          raise MessageError.new("Unknown user content type: #{type}")
        end
      end

      private def self.user_data_source(object : Hash(String, JSON::Any)) : DocumentSourceKind
        data = object["data"]? || raise MessageError.new("Media content requires data")
        DocumentSourceKind.from_json(data.to_json)
      end
    end

    struct ToolChoice
      enum Kind
        Auto
        None
        Required
        Specific
      end

      getter kind : Kind
      getter function_names : Array(String)

      def initialize(@kind : Kind, @function_names : Array(String) = [] of String)
      end

      def auto? : Bool
        @kind.auto?
      end

      def none? : Bool
        @kind.none?
      end

      def required? : Bool
        @kind.required?
      end

      def specific? : Bool
        @kind.specific?
      end

      def self.auto : self
        new(Kind::Auto)
      end

      def self.none : self
        new(Kind::None)
      end

      def self.required : self
        new(Kind::Required)
      end

      def self.specific(function_names : Array(String)) : self
        new(Kind::Specific, function_names)
      end

      # The encoding three provider wires send (`providers/openai/responses_api`,
      # `providers/xai`, `providers/openrouter`), which is a *provider's* shape
      # and not this type's: `{"type":"specific","function_names":[…]}`. The
      # type's own wire form is `#to_json`.
      def to_provider_json(json : JSON::Builder) : Nil
        json.object do
          case @kind
          in .auto?
            json.field "type", "auto"
          in .none?
            json.field "type", "none"
          in .required?
            json.field "type", "required"
          in .specific?
            json.field "type", "specific"
            json.field "function_names", @function_names
          end
        end
      end

      # The type's wire form (upstream's derived serde): externally tagged, so a
      # unit variant is its bare name and `Specific` nests its names under its
      # tag.
      def to_json(json : JSON::Builder) : Nil
        case @kind
        in .auto?     then json.string("auto")
        in .none?     then json.string("none")
        in .required? then json.string("required")
        in .specific?
          json.object do
            json.field "specific" do
              json.object { json.field "function_names", @function_names }
            end
          end
        end
      end

      # A bare name outside the vocabulary is a parse failure, as serde's would
      # be, rather than a silent `Auto`.
      def self.new(pull : JSON::PullParser) : self
        if pull.kind.string?
          case name = pull.read_string
          when "auto"     then auto
          when "none"     then none
          when "required" then required
          else
            raise MessageError.new("Unknown tool choice: #{name}")
          end
        else
          value = JSON::Any.new(pull).as_h
          specific = value["specific"]? || raise MessageError.new("A specific tool choice carries its names")
          names = specific["function_names"]?.try(&.as_a?)
          raise MessageError.new("A specific tool choice carries its function names") if names.nil?

          specific(names.map do |name|
            name.as_s? || raise MessageError.new("A tool choice's function name must be a string")
          end)
        end
      end
    end
  end
end
