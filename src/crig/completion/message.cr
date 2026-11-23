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

    struct Text
      include JSON::Serializable

      getter text : String
      getter additional_params : JSON::Any?

      def initialize(@text : String, additional_params : JSON::Any? = nil)
        @additional_params = AdditionalParams.normalize(additional_params)
      end

      def self.new(pull : JSON::PullParser)
        text = ""
        add_params = nil.as(JSON::Any?)

        pull.read_object do |key|
          case key
          when "text"              then text = pull.read_string
          when "additional_params" then add_params = JSON::Any.new(pull)
          else                          pull.skip
          end
        end

        new(text, add_params)
      end

      def self.from(text : String) : self
        new(text)
      end

      # The text's fields, for a document that tags them with its own `type`
      # (a user or assistant part, or a tool result's content).
      def write_fields(json : JSON::Builder) : Nil
        json.field "text", @text
        if params = @additional_params
          json.field "additional_params", params
        end
      end
    end

    # A tool function to call: the name of the tool and its arguments
    # (upstream `ToolFunction`). The name is a tool name, so it is never empty —
    # upstream's constructor takes a `ToolName`, and the decode below takes the
    # same door.
    struct ToolFunction
      property name : String
      getter arguments : JSON::Any

      def initialize(name : String, @arguments : JSON::Any)
        @name = ToolName.new(name).to_s
      end

      # A name assigned later is checked like a constructed one.
      def name=(name : String) : String
        @name = ToolName.new(name).to_s
      end

      def to_json(json : JSON::Builder) : Nil
        json.object do
          json.field "name", @name
          json.field "arguments", @arguments
        end
      end

      # A call a stored document carries is read through the same check as one
      # built by hand, so an empty name cannot arrive from a transcript.
      def self.new(pull : JSON::PullParser) : self
        from_value(JSON::Any.new(pull))
      end

      def self.from_json(string : String) : self
        from_value(JSON.parse(string))
      end

      private def self.from_value(value : JSON::Any) : self
        object = value.as_h? || raise MessageError.new("Tool function must be a JSON object")
        name = object["name"]?.try(&.as_s?) || raise MessageError.new("Tool function requires name")
        arguments = object["arguments"]? || raise MessageError.new("Tool function requires arguments")
        new(name, arguments)
      end
    end

    struct ProviderCallId
      getter call_id : String
      getter item_id : String?

      def initialize(@call_id : String, @item_id : String? = nil)
        raise MessageError.new("A provider call id cannot be empty") if @call_id.empty?
      end

      def to_json(json : JSON::Builder) : Nil
        json.object do
          json.field "call_id", @call_id
          if item_id = @item_id
            json.field "item_id", item_id
          end
        end
      end

      def self.new(pull : JSON::PullParser) : self
        value = JSON::Any.new(pull)
        object = value.as_h? || raise MessageError.new("Provider call identity must be a JSON object")
        call_id = object["call_id"]?.try(&.as_s?) || raise MessageError.new("Provider call identity requires call_id")
        new(call_id, object["item_id"]?.try(&.as_s?))
      end
    end

    struct ToolCall
      property signature : String?
      property additional_params : JSON::Any?
      getter id : String
      getter function : ToolFunction
      getter provider : ProviderCallId?

      def initialize(
        id : String,
        @function : ToolFunction,
        @signature : String? = nil,
        additional_params : JSON::Any? = nil,
        @provider : ProviderCallId? = nil,
      )
        @id = id.empty? ? Crig.generate_id : id
        @additional_params = AdditionalParams.normalize(additional_params)
      end

      # This call with its provider correlator (the wire's own id, which a
      # dual-identifier wire issues beside an output-item id).
      def with_call_id(call_id : String) : self
        provider = ProviderCallId.new(call_id, @provider.try(&.item_id))
        self.class.new(@id, @function, @signature, @additional_params, provider)
      end

      def with_signature(signature : String?) : self
        self.class.new(@id, @function, signature, @additional_params, @provider)
      end

      def with_additional_params(additional_params : JSON::Any?) : self
        self.class.new(@id, @function, @signature, additional_params, @provider)
      end

      # The result that answers this call (upstream `ToolCall::result`): it
      # answers under the call's own identity and name, so a pair can never
      # drift apart.
      def result(content : Array(Crig::Completion::ToolResultContent)) : Crig::Completion::ToolResult
        Crig::Completion::ToolResult.new(@id, @function.name, content, @provider)
      end

      def wire_call_id : String
        @provider.try(&.call_id) || @id
      end

      def self.from_dual_wire(item_id : String, call_id : String, function : ToolFunction) : self
        provider = call_id.empty? ? nil : ProviderCallId.new(call_id, item_id.empty? ? nil : item_id)
        new(call_id, function, provider: provider)
      end

      def to_json(json : JSON::Builder) : Nil
        json.object { write_fields(json) }
      end

      # The call's fields, for a document that tags them with its own `type`.
      def write_fields(json : JSON::Builder) : Nil
        json.field "id", @id
        if provider = @provider
          json.field "provider", provider
        end
        json.field "function", @function
        if signature = @signature
          json.field "signature", signature
        end
        if params = @additional_params
          json.field "additional_params", params
        end
      end

      def self.new(pull : JSON::PullParser) : self
        value = JSON::Any.new(pull)
        object = value.as_h? || raise MessageError.new("Tool call must be a JSON object")
        # The pre-v0.43 shape named a second id beside `id`; identity is a
        # provider correlator now (upstream's tagged `CallId`), so a document
        # carrying it names nothing recoverable and does not load.
        if object["call_id"]?
          raise MessageError.new("A tool call states its provider id in provider, not call_id")
        end
        id = object["id"]?.try(&.as_s?) || raise MessageError.new("Tool call requires id")
        function_value = object["function"]? || raise MessageError.new("Tool call requires function")
        function = ToolFunction.from_json(function_value.to_json)
        provider = object["provider"]?.try { |provider_value| ProviderCallId.from_json(provider_value.to_json) }

        new(
          id,
          function,
          signature: object["signature"]?.try(&.as_s?),
          additional_params: object["additional_params"]?,
          provider: provider,
        )
      end
    end

    struct ReasoningContent
      enum Kind
        Text
        Encrypted
        Redacted
        Summary
      end

      getter kind : Kind
      getter text : String?
      getter signature : String?
      getter data : String?
      getter summary : String?

      def initialize(
        @kind : Kind,
        @text : String? = nil,
        @signature : String? = nil,
        @data : String? = nil,
        @summary : String? = nil,
      )
      end

      def self.text(text : String, signature : String? = nil) : self
        new(Kind::Text, text: text, signature: signature)
      end

      def self.encrypted(data : String) : self
        new(Kind::Encrypted, data: data)
      end

      def self.redacted(data : String) : self
        new(Kind::Redacted, data: data)
      end

      def self.summary(text : String) : self
        new(Kind::Summary, summary: text)
      end

      def to_json(json : JSON::Builder) : Nil
        json.object do
          case @kind
          in .text?
            json.field "type", "text"
            json.field "content" do
              json.object do
                json.field "text", @text
                if signature = @signature
                  json.field "signature", signature
                end
              end
            end
          in .encrypted?
            json.field "type", "encrypted"
            json.field "content", @data
          in .redacted?
            json.field "type", "redacted"
            json.field "content" do
              json.object do
                json.field "data", @data
              end
            end
          in .summary?
            json.field "type", "summary"
            json.field "content", @summary
          end
        end
      end

      # ameba:disable Metrics/CyclomaticComplexity
      def self.new(pull : JSON::PullParser)
        type = nil
        text = nil
        signature = nil
        data = nil
        summary = nil

        pull.read_begin_object
        until pull.kind.end_object?
          key = pull.read_object_key
          case key
          when "type"
            type = pull.read_string
          when "content"
            case type
            when "text"
              pull.read_begin_object
              until pull.kind.end_object?
                nested_key = pull.read_object_key
                case nested_key
                when "text"
                  text = pull.read_string
                when "signature"
                  signature = pull.read_string
                else
                  pull.skip
                end
              end
              pull.read_end_object
            when "redacted"
              pull.read_begin_object
              until pull.kind.end_object?
                nested_key = pull.read_object_key
                if nested_key == "data"
                  data = pull.read_string
                else
                  pull.skip
                end
              end
              pull.read_end_object
            when "encrypted"
              data = pull.read_string
            when "summary"
              summary = pull.read_string
            else
              pull.skip
            end
          else
            pull.skip
          end
        end
        pull.read_end_object

        case type
        when "text"      then text(text || "", signature)
        when "encrypted" then encrypted(data || "")
        when "redacted"  then redacted(data || "")
        when "summary"   then summary(summary || "")
        else
          raise MessageError.new("Unknown reasoning content type: #{type}")
        end
      end
      # ameba:enable Metrics/CyclomaticComplexity
    end

    struct Reasoning
      getter id : String?
      getter content : Array(ReasoningContent)

      def initialize(@content : Array(ReasoningContent), @id : String? = nil)
      end

      def self.new(input : String) : self
        new_with_signature(input, nil)
      end

      def self.new_with_signature(input : String, signature : String?) : self
        new([ReasoningContent.text(input, signature)])
      end

      def optional_id(id : String?) : self
        self.class.new(@content, id)
      end

      def with_id(id : String) : self
        optional_id(id)
      end

      def with_signature(signature : String?) : self
        updated = @content.map do |item|
          if item.kind.text?
            text = item.text || ""
            ReasoningContent.text(text, signature)
          else
            item
          end
        end
        self.class.new(updated, @id)
      end

      def self.multi(input : Array(String)) : self
        new(input.map { |text| ReasoningContent.text(text) })
      end

      def self.redacted(data : String) : self
        new([ReasoningContent.redacted(data)])
      end

      def self.encrypted(data : String) : self
        new([ReasoningContent.encrypted(data)])
      end

      def self.summaries(input : Array(String)) : self
        new(input.map { |text| ReasoningContent.summary(text) })
      end

      def display_text : String
        @content.compact_map do |item|
          case item.kind
          in .text?
            item.text
          in .summary?
            item.summary
          in .redacted?
            item.data
          in .encrypted?
            nil
          end
        end.join('\n')
      end

      def first_text : String?
        item = @content.find(&.kind.text?)
        item ? item.text : nil
      end

      def first_signature : String?
        item = @content.find(&.kind.text?)
        item ? item.signature : nil
      end

      def encrypted_content : String?
        item = @content.find(&.kind.encrypted?)
        item ? item.data : nil
      end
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

    struct Image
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

      # This part's fields, for a document that tags them with its own `type`.
      def write_fields(json : JSON::Builder) : Nil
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

    struct AssistantContent
      enum Kind
        Text
        ToolCall
        Reasoning
        Image
      end

      getter kind : Kind
      getter text : Text?
      getter tool_call : ToolCall?
      getter reasoning : Reasoning?
      getter image : Image?
      # The service that issued this reasoning part, when it was sealed
      # (upstream stores a `Sealed<Reasoning>`; Crystal keeps the value and its
      # issuer side by side so unsealed, pre-v0.43 reasoning still loads). A
      # reasoning part with no issuer replays to no service.
      getter reasoning_issuer : Issuer?

      def initialize(
        @kind : Kind,
        @text : Text? = nil,
        @tool_call : ToolCall? = nil,
        @reasoning : Reasoning? = nil,
        @image : Image? = nil,
        @reasoning_issuer : Issuer? = nil,
      )
      end

      def self.text(text : String, additional_params : JSON::Any? = nil) : self
        new(Kind::Text, text: Text.new(text, additional_params))
      end

      def self.tool_call(id : String, name : String, arguments : JSON::Any) : self
        new(
          Kind::ToolCall,
          nil,
          ToolCall.new(id, ToolFunction.new(name, arguments)),
        )
      end

      def self.tool_call_with_call_id(id : String, call_id : String, name : String, arguments : JSON::Any) : self
        new(
          Kind::ToolCall,
          nil,
          ToolCall.new(id, ToolFunction.new(name, arguments), provider: ProviderCallId.new(call_id)),
        )
      end

      def self.reasoning(reasoning : String, issuer : Issuer? = nil) : self
        new(Kind::Reasoning, reasoning: Reasoning.new(reasoning), reasoning_issuer: issuer)
      end

      # Reasoning sealed to the service that issued it.
      def self.sealed_reasoning(sealed : SealedReasoning) : self
        new(Kind::Reasoning, reasoning: sealed.value, reasoning_issuer: sealed.issuer)
      end

      def self.image_base64(data : String, media_type : ImageMediaType? = nil, detail : ImageDetail? = nil) : self
        new(Kind::Image, image: Image.new(DocumentSourceKind.base64(data), media_type, detail))
      end

      def to_json(json : JSON::Builder) : Nil
        json.object do
          case @kind
          in .text?
            text = @text || raise MessageError.new("Assistant text content is missing text")
            json.field "type", "text"
            text.write_fields(json)
          in .tool_call?
            tool_call = @tool_call || raise MessageError.new("Assistant tool call content is missing its call")
            json.field "type", "toolcall"
            tool_call.write_fields(json)
          in .reasoning?
            reasoning = @reasoning || raise MessageError.new("Assistant reasoning content is missing reasoning")
            json.field "type", "reasoning"
            if issuer = @reasoning_issuer
              json.field "issuer", issuer.name
            end
            if id = reasoning.id
              json.field "id", id
            end
            json.field "content" do
              json.array do
                reasoning.content.each(&.to_json(json))
              end
            end
          in .image?
            image = @image || raise MessageError.new("Assistant image content is missing image")
            json.field "type", "image"
            image.write_fields(json)
          end
        end
      end

      def self.new(pull : JSON::PullParser) : self
        value = JSON::Any.new(pull)
        object = value.as_h? || raise MessageError.new("Assistant content must be a JSON object")
        type = object["type"]?.try(&.as_s?) || raise MessageError.new("Assistant content requires a type tag")

        case type
        when "text"
          text = object["text"]?.try(&.as_s?) || raise MessageError.new("Tagged assistant text content requires text")
          self.text(text, object["additional_params"]?)
        when "toolcall"
          new(Kind::ToolCall, tool_call: ToolCall.from_json(value.to_json))
        when "reasoning"
          contents = object["content"]?.try(&.as_a?).try do |items|
            items.map { |item| ReasoningContent.from_json(item.to_json) }
          end || raise MessageError.new("Tagged assistant reasoning content requires content")
          issuer = object["issuer"]?.try(&.as_s?).try { |name| Issuer.new(name) }
          new(Kind::Reasoning, reasoning: Reasoning.new(contents, object["id"]?.try(&.as_s?)), reasoning_issuer: issuer)
        when "image"
          data = object["data"]? || raise MessageError.new("Tagged assistant image content requires data")
          media_type = object["media_type"]?.try(&.as_s?).try { |name| StoredMedia.parse(ImageMediaType, name) }
          detail = object["detail"]?.try(&.as_s?).try { |name| ImageDetail.parse(name.capitalize) }
          new(Kind::Image, image: Image.new(DocumentSourceKind.from_json(data.to_json), media_type, detail, object["additional_params"]?))
        else
          raise MessageError.new("Unknown assistant content type: #{type}")
        end
      end
    end

    struct Message
      enum Role
        User
        Assistant
        System
      end

      getter role : Role
      getter content : Array(UserContent | AssistantContent)
      getter id : String?

      def initialize(@role : Role, @content : Array(UserContent | AssistantContent), @id : String? = nil)
      end

      # Compatibility constructor for callers still building the pre-v0.42
      # non-empty wrapper. The canonical message contract is an ordered Array.
      def initialize(role : Role, content : Crig::OneOrMany(UserContent | AssistantContent), id : String? = nil)
        initialize(role, content.to_a, id)
      end

      # Whether a service replaying reasoning `issuers` issued has anything to
      # read in this message: false only for an assistant message whose every
      # part is reasoning none of them opens.
      def replays_to(issuers : Enumerable(Issuer)) : Bool
        return true unless @role.assistant?

        @content.any? do |part|
          content = part.as(AssistantContent)
          if content.kind.reasoning?
            if issuer = content.reasoning_issuer
              issuers.any?(&.accepts(issuer))
            else
              false
            end
          else
            true
          end
        end
      end

      def self.user(text : String) : self
        new(Role::User, Crig::OneOrMany(UserContent | AssistantContent).one(UserContent.text(text)))
      end

      def self.system(text : String) : self
        new(Role::System, Crig::OneOrMany(UserContent | AssistantContent).one(UserContent.text(text)))
      end

      def self.user(content : UserContent) : self
        new(Role::User, Crig::OneOrMany(UserContent | AssistantContent).one(content))
      end

      def self.user(contents : Array(UserContent)) : self
        mixed = contents.map(&.as(UserContent | AssistantContent))
        new(Role::User, Crig::OneOrMany(UserContent | AssistantContent).many(mixed))
      end

      def self.user(contents : Crig::OneOrMany(UserContent)) : self
        new(Role::User, contents.map_one_or_many(&.as(UserContent | AssistantContent)))
      end

      def self.assistant(text : String) : self
        new(Role::Assistant, Crig::OneOrMany(UserContent | AssistantContent).one(AssistantContent.text(text)))
      end

      def self.assistant_with_id(id : String, text : String) : self
        new(Role::Assistant, Crig::OneOrMany(UserContent | AssistantContent).one(AssistantContent.text(text)), id)
      end

      def self.tool_result(id : String, content : String) : self
        new(Role::User, Crig::OneOrMany(UserContent | AssistantContent).one(
          UserContent.tool_result(id, Crig::OneOrMany(ToolResultContent).one(ToolResultContent.text(content)))
        ))
      end

      def self.tool_result_with_call_id(id : String, call_id : String?, content : String) : self
        result_content = Crig::OneOrMany(ToolResultContent).one(ToolResultContent.text(content))
        user_content = call_id ? UserContent.tool_result_with_call_id(id, call_id, result_content) : UserContent.tool_result(id, result_content)
        new(Role::User, Crig::OneOrMany(UserContent | AssistantContent).one(user_content))
      end

      def self.from(text : Text) : self
        user(text.text)
      end

      def self.from(text : String) : self
        user(text)
      end

      def self.from(image : Image) : self
        new(Role::User, Crig::OneOrMany(UserContent | AssistantContent).one(UserContent.new(UserContent::Kind::Image, image: image)))
      end

      def self.from(audio : Audio) : self
        new(Role::User, Crig::OneOrMany(UserContent | AssistantContent).one(UserContent.new(UserContent::Kind::Audio, audio: audio)))
      end

      def self.from(document : Document) : self
        new(Role::User, Crig::OneOrMany(UserContent | AssistantContent).one(UserContent.new(UserContent::Kind::Document, document: document)))
      end

      def self.from(content : UserContent) : self
        new(Role::User, Crig::OneOrMany(UserContent | AssistantContent).one(content))
      end

      def self.from(content : AssistantContent) : self
        new(Role::Assistant, Crig::OneOrMany(UserContent | AssistantContent).one(content))
      end

      def self.from(content : Crig::OneOrMany(UserContent)) : self
        new(Role::User, content.map_one_or_many(&.as(UserContent | AssistantContent)))
      end

      def self.from(content : Crig::OneOrMany(AssistantContent)) : self
        new(Role::Assistant, content.map_one_or_many(&.as(UserContent | AssistantContent)))
      end

      def self.from(tool_call : ToolCall) : self
        from(AssistantContent.new(AssistantContent::Kind::ToolCall, nil, tool_call))
      end

      def self.from(tool_result : ToolResult) : self
        from(UserContent.new(UserContent::Kind::ToolResult, tool_result: tool_result))
      end

      def self.from(tool_result_content : ToolResultContent) : self
        from(UserContent.new(
          UserContent::Kind::ToolResult,
          tool_result: ToolResult.new(Crig.generate_id, "tool_result", [tool_result_content]),
        ))
      end

      def rag_text : String?
        return unless @role.user? || @role.system?
        @content.each do |item|
          if item.is_a?(UserContent) && item.kind.text?
            text = item.text
            return text.text if text
          end
        end
        nil
      end

      # A message as the v0.43 shape stores it (upstream
      # `completion::message::Message`, `#[serde(tag = "role", rename_all =
      # "lowercase")]`): a role-tagged object whose `content` is the system text
      # alone for a system message, the user-visible parts for a user message,
      # and the assistant's id beside its parts. Each part keeps its own `type`
      # tag, so a tool call's ids and a reasoning block's signature and issuer
      # survive the round trip.
      def to_json(json : JSON::Builder) : Nil
        json.object do
          json.field "role", @role.to_s.downcase
          case @role
          in .system?
            json.field "content", system_text
          in .assistant?
            json.field "id", @id
            json.field "content" do
              write_content(json)
            end
          in .user?
            json.field "content" do
              write_content(json)
            end
          end
        end
      end

      # A message a host stored, in the shape `to_json` writes.
      def self.new(pull : JSON::PullParser)
        value = JSON::Any.new(pull)
        object = value.as_h? || raise MessageError.new("Message must be a JSON object")
        role = object["role"]?.try(&.as_s?) || raise MessageError.new("Message requires a role")

        case role
        when "system"
          system(object["content"]?.try(&.as_s?) ||
                 raise MessageError.new("System message requires content text"))
        when "user"
          new(
            Role::User,
            message_content(object, role).map do |item|
              UserContent.from_json(item.to_json).as(UserContent | AssistantContent)
            end,
          )
        when "assistant"
          new(
            Role::Assistant,
            message_content(object, role).map do |item|
              AssistantContent.from_json(item.to_json).as(UserContent | AssistantContent)
            end,
            object["id"]?.try(&.as_s?),
          )
        else
          raise MessageError.new("Unknown message role: #{role}")
        end
      end

      private def write_content(json : JSON::Builder) : Nil
        json.array do
          @content.each do |part|
            case part
            in UserContent      then part.to_json(json)
            in AssistantContent then part.to_json(json)
            end
          end
        end
      end

      # The text a system message states. Upstream stores a system message's
      # content as one string, so a system message holding anything else is a
      # message that shape cannot carry.
      private def system_text : String
        part = @content.first?
        text = part.try { |item| item.as?(UserContent).try(&.text) }
        if @content.size == 1 && text
          text.text
        else
          raise MessageError.new("A system message stores exactly one text")
        end
      end

      private def self.message_content(object : Hash(String, JSON::Any), role : String) : Array(JSON::Any)
        object["content"]?.try(&.as_a?) ||
          raise MessageError.new("A #{role} message requires an array of content")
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
