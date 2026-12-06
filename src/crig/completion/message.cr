require "./message_error"
require "./tool_result"
require "./message/message"
require "./assistant_content"
require "./image"
require "./reasoning"
require "./tool_call"
require "./provider_call_id"
require "./call_id"
require "./tool_function"
require "./text"
require "./stored_media"

module Crig
  module Completion
    # The response error a provider that reported success while returning
    # nothing gets (upstream `completion::message::EMPTY_RESPONSE_ERROR`).
    EMPTY_RESPONSE_ERROR = "Response contained no message or tool call (empty)"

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

    struct ToolChoice
      enum Kind
        Auto
        None
        Required
        Specific
      end

      getter kind : Kind
      getter function_names : Array(ToolName)

      def initialize(@kind : Kind, function_names : Array(ToolName) | Array(String) = [] of ToolName)
        @function_names = function_names.map { |name| ToolName.from(name) }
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

      def self.specific(function_names : Array(ToolName) | Array(String)) : self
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

require "./tool_result_content"
require "./user_content"
