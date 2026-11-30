require "./stored_object"

module Crig
  module Completion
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
        object = StoredObject.new(pull, "User content must be a JSON object")
        type = object.string?("type") || raise MessageError.new("User content requires a type tag")

        case type
        when "text"
          object.required("text", String, "User text content requires text")
          new(Kind::Text, text: object.decode(Text))
        when "toolresult"
          new(Kind::ToolResult, tool_result: object.decode(ToolResult))
        when "image"
          new(Kind::Image, image: Image.new(
            user_data_source(object),
            object.optional("media_type", String).try { |name| StoredMedia.parse(ImageMediaType, name) },
            object.optional("detail", String).try { |name| ImageDetail.parse(name.capitalize) },
            object.optional("additional_params", JSON::Any),
          ))
        when "audio"
          new(Kind::Audio, audio: Audio.new(
            user_data_source(object),
            object.optional("media_type", String).try { |name| StoredMedia.parse(AudioMediaType, name) },
            object.optional("additional_params", JSON::Any),
          ))
        when "video"
          new(Kind::Video, video: Video.new(
            user_data_source(object),
            object.optional("media_type", String).try { |name| StoredMedia.parse(VideoMediaType, name) },
            object.optional("additional_params", JSON::Any),
          ))
        when "document"
          new(Kind::Document, document: Document.new(
            user_data_source(object),
            object.optional("media_type", String).try { |name| StoredMedia.parse(DocumentMediaType, name) },
            object.optional("additional_params", JSON::Any),
          ))
        else
          raise MessageError.new("Unknown user content type: #{type}")
        end
      end

      private def self.user_data_source(object : StoredObject) : DocumentSourceKind
        object.required("data", DocumentSourceKind, "Media content requires data")
      end
    end
  end
end
