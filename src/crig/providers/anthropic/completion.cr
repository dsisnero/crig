module Crig
  module Providers
    module Anthropic
      CLAUDE_4_OPUS     = "claude-opus-4-0"
      CLAUDE_4_SONNET   = "claude-sonnet-4-0"
      CLAUDE_3_7_SONNET = "claude-3-7-sonnet-latest"
      CLAUDE_3_5_SONNET = "claude-3-5-sonnet-latest"
      CLAUDE_3_5_HAIKU  = "claude-3-5-haiku-latest"
      CLAUDE_FABLE_5_1  = "claude-fable-5-1"
      CLAUDE_FABLE_5    = "claude-fable-5"
      CLAUDE_OPUS_5_5   = "claude-opus-5-5"
      CLAUDE_OPUS_5     = "claude-opus-5"
      CLAUDE_SONNET_5_5 = "claude-sonnet-5-5"
      CLAUDE_SONNET_5   = "claude-sonnet-5"
      CLAUDE_OPUS_4_6   = "claude-opus-4-6"
      CLAUDE_OPUS_4_7   = "claude-opus-4-7"
      CLAUDE_OPUS_4_8   = "claude-opus-4-8"
      CLAUDE_SONNET_4_6 = "claude-sonnet-4-6"
      CLAUDE_HAIKU_4_5  = "claude-haiku-4-5"

      # The Anthropic Messages API requires tool_use.input to be a JSON OBJECT.
      # ToolCall.function.arguments can arrive as a JSON-encoded STRING or as
      # null/empty; coerce to an object at the send boundary.
      def self.coerce_tool_input(input : JSON::Any) : JSON::Any
        case raw = input.raw
        when Hash(String, JSON::Any)
          input
        when String
          begin
            parsed = JSON.parse(raw)
            if parsed.as_h?
              parsed
            else
              JSON.parse(%({}))
            end
          rescue JSON::ParseException
            JSON.parse(%({}))
          end
        else
          JSON.parse(%({}))
        end
      end

      ANTHROPIC_VERSION_2023_01_01 = "2023-01-01"
      ANTHROPIC_VERSION_2023_06_01 = "2023-06-01"

      # A cache marker's lifetime (upstream `CacheTtl`). Five minutes is the
      # API's default, stated explicitly when a caller asks for it.
      enum CacheTtl
        FiveMinutes
        OneHour

        def to_wire : String
          case self
          in .five_minutes? then "5m"
          in .one_hour?     then "1h"
          end
        end

        # The lifetime a stored name states, or nil for one this build does not
        # know.
        def self.from_wire?(name : String) : self?
          case name
          when "5m" then FiveMinutes
          when "1h" then OneHour
          end
        end
      end

      struct CacheControl
        enum Kind
          Ephemeral
        end

        getter kind : Kind
        getter ttl : CacheTtl?

        def initialize(@kind : Kind, @ttl : CacheTtl? = nil)
        end

        def self.ephemeral : self
          new(Kind::Ephemeral)
        end

        def self.ephemeral_1h : self
          new(Kind::Ephemeral, CacheTtl::OneHour)
        end

        def self.from_json_value(value : JSON::Any) : self
          fields = value.as_h? || raise Crig::EncodeError.request("Invalid Anthropic cache_control payload")
          unless fields["type"]?.try(&.as_s?) == "ephemeral"
            raise Crig::EncodeError.request("Invalid Anthropic cache_control payload")
          end

          ttl = case fields["ttl"]?.try(&.as_s?)
                when nil
                  nil
                when "5m"
                  CacheTtl::FiveMinutes
                when "1h"
                  CacheTtl::OneHour
                else
                  raise Crig::EncodeError.request("Invalid Anthropic cache_control payload")
                end
          new(Kind::Ephemeral, ttl)
        end

        def to_json(json : JSON::Builder) : Nil
          json.object do
            json.field "type", "ephemeral"
            if ttl = @ttl
              json.field "ttl", ttl.to_wire
            end
          end
        end
      end

      enum Role
        User
        Assistant
        System

        def to_wire : String
          to_s.downcase
        end

        def self.from_json_value(value : JSON::Any) : self
          parse(value.as_s)
        end
      end

      enum ImageFormat
        JPEG
        PNG
        GIF
        WEBP

        def to_wire : String
          case self
          in .jpeg? then "image/jpeg"
          in .png?  then "image/png"
          in .gif?  then "image/gif"
          in .webp? then "image/webp"
          end
        end

        def self.from_json_value(value : JSON::Any) : self
          from_wire(value.as_s)
        end

        def self.from_wire(value : String) : self
          case value
          when "image/jpeg" then JPEG
          when "image/png"  then PNG
          when "image/gif"  then GIF
          when "image/webp" then WEBP
          else
            raise Crig::Completion::MessageError.new("Unsupported image media type: #{value}")
          end
        end

        def self.from_core(media_type : Crig::Completion::ImageMediaType) : self
          case media_type
          when Crig::Completion::ImageMediaType::JPEG then JPEG
          when Crig::Completion::ImageMediaType::PNG  then PNG
          when Crig::Completion::ImageMediaType::GIF  then GIF
          when Crig::Completion::ImageMediaType::WEBP then WEBP
          else
            raise Crig::Completion::MessageError.new("Unsupported image media type: #{media_type}")
          end
        end

        def to_core : Crig::Completion::ImageMediaType
          case self
          in .jpeg? then Crig::Completion::ImageMediaType::JPEG
          in .png?  then Crig::Completion::ImageMediaType::PNG
          in .gif?  then Crig::Completion::ImageMediaType::GIF
          in .webp? then Crig::Completion::ImageMediaType::WEBP
          end
        end
      end

      enum DocumentFormat
        PDF

        def to_wire : String
          "application/pdf"
        end

        def self.from_json_value(value : JSON::Any) : self
          case value.as_s
          when "application/pdf" then PDF
          else
            raise Crig::Completion::MessageError.new("Unsupported document media type: #{value.as_s}")
          end
        end
      end

      enum PlainTextMediaType
        Plain

        def to_wire : String
          "text/plain"
        end
      end

      enum SourceType
        BASE64
        URL
        TEXT

        def self.from_core(format : Crig::Completion::ContentFormat) : self
          case format
          in .base64? then BASE64
          in .url?    then URL
          in .string? then TEXT
          end
        end

        def to_core : Crig::Completion::ContentFormat
          case self
          in .base64? then Crig::Completion::ContentFormat::Base64
          in .url?    then Crig::Completion::ContentFormat::Url
          in .text?   then Crig::Completion::ContentFormat::String
          end
        end
      end

      struct ImageSource
        enum Kind
          Base64
          Url
        end

        getter kind : Kind
        getter data : String?
        getter media_type : ImageFormat?
        getter url : String?

        def initialize(@kind : Kind, @data : String? = nil, @media_type : ImageFormat? = nil, @url : String? = nil)
        end

        def self.base64(data : String, media_type : ImageFormat) : self
          new(Kind::Base64, data: data, media_type: media_type)
        end

        def self.url(url : String) : self
          new(Kind::Url, url: url)
        end

        def self.from_json_value(value : JSON::Any) : self
          hash = value.as_h
          case hash["type"].as_s
          when "base64"
            base64(hash["data"].as_s, ImageFormat.from_json_value(hash["media_type"]))
          when "url"
            url(hash["url"].as_s)
          else
            raise Crig::Completion::MessageError.new("Unsupported image source type: #{hash["type"].as_s}")
          end
        end

        def to_json(json : JSON::Builder) : Nil
          json.object do
            case @kind
            in .base64?
              json.field "type", "base64"
              json.field "data", @data
              json.field "media_type", (@media_type || raise "Missing image media type").to_wire
            in .url?
              json.field "type", "url"
              json.field "url", @url
            end
          end
        end
      end

      struct DocumentSource
        enum Kind
          Base64
          Text
          Url
          File
        end

        getter kind : Kind
        getter data : String?
        getter media_type : (DocumentFormat | PlainTextMediaType)?
        getter url : String?
        getter file_id : String?

        def initialize(
          @kind : Kind,
          @data : String? = nil,
          @media_type : (DocumentFormat | PlainTextMediaType)? = nil,
          @url : String? = nil,
          @file_id : String? = nil,
        )
        end

        def self.base64(data : String, media_type : DocumentFormat) : self
          new(Kind::Base64, data: data, media_type: media_type)
        end

        def self.text(data : String, media_type : PlainTextMediaType = PlainTextMediaType::Plain) : self
          new(Kind::Text, data: data, media_type: media_type)
        end

        def self.url(url : String) : self
          new(Kind::Url, url: url)
        end

        def self.file(file_id : String) : self
          new(Kind::File, file_id: file_id)
        end

        def self.from_json_value(value : JSON::Any) : self
          hash = value.as_h
          case hash["type"].as_s
          when "base64"
            base64(hash["data"].as_s, DocumentFormat.from_json_value(hash["media_type"]))
          when "text"
            text(hash["data"].as_s)
          when "url"
            url(hash["url"].as_s)
          when "file"
            file(hash["file_id"].as_s)
          else
            raise Crig::Completion::MessageError.new("Unsupported document source type: #{hash["type"].as_s}")
          end
        end

        def to_json(json : JSON::Builder) : Nil
          json.object do
            case @kind
            in .base64?
              json.field "type", "base64"
              json.field "data", @data
              json.field "media_type", (@media_type.as?(DocumentFormat) || raise "Missing document format").to_wire
            in .text?
              json.field "type", "text"
              json.field "data", @data
              json.field "media_type", ((@media_type.as?(PlainTextMediaType)) || PlainTextMediaType::Plain).to_wire
            in .url?
              json.field "type", "url"
              json.field "url", @url
            in .file?
              json.field "type", "file"
              json.field "file_id", @file_id
            end
          end
        end
      end

      struct ToolResultContent
        enum Kind
          Text
          Image
        end

        getter kind : Kind
        getter text : String?
        getter image : ImageSource?

        def initialize(@kind : Kind, @text : String? = nil, @image : ImageSource? = nil)
        end

        def self.text(text : String) : self
          new(Kind::Text, text: text)
        end

        def self.image(source : ImageSource) : self
          new(Kind::Image, image: source)
        end

        def self.from_json_value(value : JSON::Any) : self
          if type = value.as_h["type"]?.try(&.as_s?)
            case type
            when "text"
              text(value["text"].as_s)
            when "image"
              image(ImageSource.from_json_value(value["source"]))
            else
              raise Crig::Completion::MessageError.new("Unsupported tool result content type: #{type}")
            end
          elsif inline = value.as_s?
            text(inline)
          else
            raise Crig::Completion::MessageError.new("Unsupported tool result content payload")
          end
        end

        def to_json(json : JSON::Builder) : Nil
          json.object do
            case @kind
            in .text?
              json.field "type", "text"
              json.field "text", @text
            in .image?
              json.field "type", "image"
              json.field "source" { (@image || raise "Missing tool result image").to_json(json) }
            end
          end
        end

        def to_core : Crig::Completion::ToolResultContent
          case @kind
          in .text?
            Crig::Completion::ToolResultContent.text(@text || "")
          in .image?
            source = @image || raise Crig::Completion::MessageError.new("Missing tool result image")
            case source.kind
            in .base64?
              Crig::Completion::ToolResultContent.image_base64(
                source.data || "",
                source.media_type.as(ImageFormat).to_core,
                nil,
              )
            in .url?
              Crig::Completion::ToolResultContent.image_url(source.url || "", nil, nil)
            end
          end
        end
      end

      ANTHROPIC_RAW_CONTENT_KEY = "anthropic_content"

      struct CitationsConfig
        include JSON::Serializable

        getter? enabled : Bool

        def initialize(@enabled : Bool)
        end
      end

      struct Citation
        include JSON::Serializable

        enum Kind
          CharLocation
          PageLocation
          ContentBlockLocation
          SearchResultLocation
          WebSearchResultLocation
          Unknown
        end

        getter kind : Kind
        getter raw : JSON::Any

        def initialize(@kind : Kind, @raw : JSON::Any)
        end

        def self.new(pull : JSON::PullParser)
          raw = JSON::Any.new(pull)
          kind = if hash = raw.as_h?
                   case hash["type"]?.try(&.as_s?)
                   when "char_location"              then Kind::CharLocation
                   when "page_location"              then Kind::PageLocation
                   when "content_block_location"     then Kind::ContentBlockLocation
                   when "search_result_location"     then Kind::SearchResultLocation
                   when "web_search_result_location" then Kind::WebSearchResultLocation
                   else                                   Kind::Unknown
                   end
                 else
                   Kind::Unknown
                 end
          validate_known_payload!(kind, raw)
          new(kind, raw)
        end

        private def self.validate_known_payload!(kind : Kind, raw : JSON::Any) : Nil
          return if kind.unknown?

          fields = raw.as_h? || raise Crig::Completion::MessageError.new("Citation payload must be an object")
          required = case kind
                     in .char_location?
                       {"cited_text", "document_index", "start_char_index", "end_char_index"}
                     in .page_location?
                       {"cited_text", "document_index", "start_page_number", "end_page_number"}
                     in .content_block_location?
                       {"cited_text", "document_index", "start_block_index", "end_block_index"}
                     in .search_result_location?
                       {"cited_text", "source", "search_result_index", "start_block_index", "end_block_index"}
                     in .web_search_result_location?
                       {"cited_text", "url", "encrypted_index"}
                     in .unknown?
                       return
                     end
          missing = required.reject { |field| fields.has_key?(field) }
          return if missing.empty?

          raise Crig::Completion::MessageError.new("Citation payload is missing required fields: #{missing.join(", ")}")
        end
      end

      struct Content
        enum Kind
          Text
          Image
          ToolUse
          ToolResult
          Document
          Thinking
          RedactedThinking
          ServerToolUse
          WebSearchToolResult
          CodeExecutionToolResult
          # A leading `fallback` marker (upstream's opaque block): the model a
          # refused turn was re-run on, carried verbatim.
          Fallback
        end

        getter kind : Kind
        getter text : String?
        property cache_control : CacheControl?
        getter source : (ImageSource | DocumentSource)?
        getter id : String?
        getter name : String?
        getter input : JSON::Any?
        getter tool_use_id : String?
        getter tool_result_content : Crig::OneOrMany(ToolResultContent)?
        getter is_error : Bool?
        getter thinking : String?
        getter signature : String?
        getter data : String?
        getter citations : Array(Citation)?
        getter document_title : String?
        getter document_context : String?
        getter document_citations_enabled : Bool?
        getter raw_provider_content : JSON::Any?

        def initialize(
          @kind : Kind,
          @text : String? = nil,
          @cache_control : CacheControl? = nil,
          @source : (ImageSource | DocumentSource)? = nil,
          @id : String? = nil,
          @name : String? = nil,
          @input : JSON::Any? = nil,
          @tool_use_id : String? = nil,
          @tool_result_content : Crig::OneOrMany(ToolResultContent)? = nil,
          @is_error : Bool? = nil,
          @thinking : String? = nil,
          @signature : String? = nil,
          @data : String? = nil,
          @citations : Array(Citation)? = nil,
          @document_title : String? = nil,
          @document_context : String? = nil,
          @document_citations_enabled : Bool? = nil,
          @raw_provider_content : JSON::Any? = nil,
        )
        end

        def self.text(text : String, cache_control : CacheControl? = nil, citations : Array(Citation)? = nil) : self
          new(Kind::Text, text: text, cache_control: cache_control, citations: citations)
        end

        def self.image(source : ImageSource, cache_control : CacheControl? = nil) : self
          new(Kind::Image, source: source, cache_control: cache_control)
        end

        def self.tool_use(id : String, name : String, input : JSON::Any) : self
          new(Kind::ToolUse, id: id, name: name, input: input)
        end

        def self.tool_result(tool_use_id : String, content : Crig::OneOrMany(ToolResultContent), is_error : Bool? = nil, cache_control : CacheControl? = nil) : self
          new(Kind::ToolResult, tool_use_id: tool_use_id, tool_result_content: content, is_error: is_error, cache_control: cache_control)
        end

        def self.document(source : DocumentSource, cache_control : CacheControl? = nil) : self
          new(Kind::Document, source: source, cache_control: cache_control)
        end

        def self.thinking(thinking : String, signature : String? = nil) : self
          new(Kind::Thinking, thinking: thinking, signature: signature)
        end

        def self.redacted_thinking(data : String) : self
          new(Kind::RedactedThinking, data: data)
        end

        def self.server_tool_use(id : String, name : String, input : JSON::Any = JSON.parse(%({}))) : self
          new(Kind::ServerToolUse, id: id, name: name, input: input)
        end

        def self.web_search_tool_result(tool_use_id : String, raw_provider_content : JSON::Any? = nil) : self
          new(Kind::WebSearchToolResult, tool_use_id: tool_use_id, raw_provider_content: raw_provider_content)
        end

        def self.code_execution_tool_result(tool_use_id : String, content : Array(ToolResultContent), raw_provider_content : JSON::Any? = nil) : self
          result_content = content.empty? ? nil : Crig::OneOrMany(ToolResultContent).many(content)
          new(Kind::CodeExecutionToolResult, tool_use_id: tool_use_id, tool_result_content: result_content, raw_provider_content: raw_provider_content)
        end

        def self.from_json_value(value : JSON::Any) : self # ameba:disable Metrics/CyclomaticComplexity
          if string = value.as_s?
            return text(string)
          end

          hash = value.as_h
          case hash["type"].as_s
          when "text"
            citations = hash["citations"]?.try do |val|
              if val.raw.nil?
                [] of Citation
              else
                val.as_a.map { |citation| Citation.from_json(citation.to_json) }
              end
            end
            new(Kind::Text, text: hash["text"].as_s, cache_control: parse_cache_control(hash["cache_control"]?), citations: citations)
          when "image"
            image(ImageSource.from_json_value(hash["source"]), parse_cache_control(hash["cache_control"]?))
          when "tool_use"
            tool_use(hash["id"].as_s, hash["name"].as_s, hash["input"])
          when "tool_result"
            raw_content = hash["content"]
            content = if text = raw_content.as_s?
                        Crig::OneOrMany(ToolResultContent).one(ToolResultContent.text(text))
                      else
                        Crig::OneOrMany(ToolResultContent).many(raw_content.as_a.map { |entry| ToolResultContent.from_json_value(entry) })
                      end
            tool_result(hash["tool_use_id"].as_s, content, hash["is_error"]?.try(&.as_bool), parse_cache_control(hash["cache_control"]?))
          when "document"
            new(
              Kind::Document,
              source: DocumentSource.from_json_value(hash["source"]),
              cache_control: parse_cache_control(hash["cache_control"]?),
              document_title: hash["title"]?.try(&.as_s?),
              document_context: hash["context"]?.try(&.as_s?),
              document_citations_enabled: hash["citations"]?.try(&.as_h?).try(&.["enabled"]?.try(&.as_bool?)),
            )
          when "thinking"
            thinking(hash["thinking"].as_s, hash["signature"]?.try(&.as_s?))
          when "redacted_thinking"
            redacted_thinking(hash["data"].as_s)
          when "server_tool_use"
            server_tool_use(hash["id"].as_s, hash["name"].as_s, hash["input"]? || JSON.parse(%({})))
          when "web_search_tool_result"
            web_search_tool_result(hash["tool_use_id"].as_s, value)
          when "fallback"
            new(Kind::Fallback, raw_provider_content: value)
          when "code_execution_tool_result"
            raw_content = hash["content"]
            content = raw_content.as_a?.try(&.compact_map { |entry| ToolResultContent.from_json_value(entry) rescue nil }) || [] of ToolResultContent
            code_execution_tool_result(hash["tool_use_id"].as_s, content, value)
          else
            raise Crig::Completion::MessageError.new("Unsupported Anthropic content type: #{hash["type"].as_s}")
          end
        end

        # ameba:disable Metrics/CyclomaticComplexity
        def to_json(json : JSON::Builder) : Nil
          if (@kind.code_execution_tool_result? || @kind.web_search_tool_result? || @kind.fallback?) && (raw = @raw_provider_content)
            raw.to_json(json)
            return
          end

          json.object do
            case @kind
            in .text?
              json.field "type", "text"
              json.field "text", @text
              if citations = @citations
                unless citations.empty?
                  json.field "citations" do
                    json.array { citations.each(&.raw.to_json(json)) }
                  end
                end
              end
              emit_cache_control(json)
            in .image?
              json.field "type", "image"
              json.field "source" { (@source.as?(ImageSource) || raise "Missing image source").to_json(json) }
              emit_cache_control(json)
            in .tool_use?
              json.field "type", "tool_use"
              json.field "id", @id
              json.field "name", @name
              json.field "input" { (@input || JSON::Any.new(nil)).to_json(json) }
            in .tool_result?
              json.field "type", "tool_result"
              json.field "tool_use_id", @tool_use_id
              json.field "content" do
                content = @tool_result_content || raise "Missing tool result content"
                if content.size == 1 && content.first.kind.text?
                  json.string(content.first.text || "")
                else
                  json.array { content.each(&.to_json(json)) }
                end
              end
              json.field "is_error", @is_error unless @is_error.nil?
              emit_cache_control(json)
            in .document?
              json.field "type", "document"
              json.field "source" { (@source.as?(DocumentSource) || raise "Missing document source").to_json(json) }
              json.field "title", @document_title unless @document_title.nil?
              json.field "context", @document_context unless @document_context.nil?
              if enabled = @document_citations_enabled
                json.field "citations" do
                  json.object { json.field "enabled", enabled }
                end
              end
              emit_cache_control(json)
            in .thinking?
              json.field "type", "thinking"
              json.field "thinking", @thinking
              json.field "signature", @signature unless @signature.nil?
            in .redacted_thinking?
              json.field "type", "redacted_thinking"
              json.field "data", @data
            in .server_tool_use?
              json.field "type", "server_tool_use"
              json.field "id", @id
              json.field "name", @name
              json.field "input" { (@input || JSON::Any.new(nil)).to_json(json) }
            in .web_search_tool_result?
              json.field "type", "web_search_tool_result"
              json.field "tool_use_id", @tool_use_id
            in .code_execution_tool_result?
              json.field "type", "code_execution_tool_result"
              json.field "tool_use_id", @tool_use_id
              json.field "content" do
                content = @tool_result_content || raise "Missing tool result content"
                json.array { content.each(&.to_json(json)) }
              end
            in .fallback?
              # Written back as the provider stated it (the raw block returned
              # above), so a fallback marker replays verbatim.
            end
          end
        end

        # ameba:disable Metrics/CyclomaticComplexity
        def to_core_assistant_content : Crig::Completion::AssistantContent
          if @kind.text?
            additional_params = @citations.try do |citations|
              citations.empty? ? nil : JSON.parse({"citations" => citations.map(&.raw)}.to_json)
            end
            Crig::Completion::AssistantContent.text(@text || "", additional_params)
          elsif @kind.tool_use?
            Crig::Completion::AssistantContent.tool_call(@id || "", @name || "", @input || JSON::Any.new(nil))
          elsif @kind.thinking?
            Crig::Completion::AssistantContent.new(
              Crig::Completion::AssistantContent::Kind::Reasoning,
              reasoning: Crig::Completion::Reasoning.new_with_signature(@thinking || "", @signature),
              reasoning_issuer: Crig::Completion::Issuer.new(Crig::Providers::Anthropic::ISSUER),
            )
          elsif @kind.redacted_thinking?
            Crig::Completion::AssistantContent.new(
              Crig::Completion::AssistantContent::Kind::Reasoning,
              reasoning: Crig::Completion::Reasoning.redacted(@data || ""),
              reasoning_issuer: Crig::Completion::Issuer.new(Crig::Providers::Anthropic::ISSUER),
            )
          elsif @kind.code_execution_tool_result?
            parts = @tool_result_content.try(&.to_a) || [] of ToolResultContent
            text = parts.compact_map(&.text).join("\n")
            Crig::Completion::AssistantContent.text(text)
          else
            raise Crig::Completion::MessageError.new("Content did not contain a message, tool call, or reasoning")
          end
        end

        def document_additional_params : JSON::Any?
          fields = {} of String => JSON::Any
          fields["title"] = JSON::Any.new(@document_title) if @document_title
          fields["context"] = JSON::Any.new(@document_context) if @document_context
          if enabled = @document_citations_enabled
            fields["citations"] = JSON.parse({"enabled" => enabled}.to_json)
          end
          fields.empty? ? nil : JSON.parse(fields.to_json)
        end

        private def emit_cache_control(json : JSON::Builder) : Nil
          if cache = @cache_control
            json.field "cache_control" { cache.to_json(json) }
          end
        end

        private def self.parse_cache_control(value : JSON::Any?) : CacheControl?
          return unless value
          value["ttl"]?.try(&.as_s?) == "1h" ? CacheControl.ephemeral_1h : CacheControl.ephemeral
        end
      end

      struct Message
        getter role : Role
        getter content : Crig::OneOrMany(Content)

        def initialize(@role : Role, @content : Crig::OneOrMany(Content))
        end

        def self.from_json_value(value : JSON::Any) : self
          hash = value.as_h
          content = if raw = hash["content"].as_s?
                      Crig::OneOrMany(Content).one(Content.text(raw))
                    else
                      Crig::OneOrMany(Content).many(hash["content"].as_a.map { |entry| Content.from_json_value(entry) })
                    end
          new(Role.from_json_value(hash["role"]), content)
        end

        def self.from_core_message(message : Crig::Completion::Message) : self
          case message.role
          in .user?
            new(
              Role::User,
              Crig::OneOrMany(Content).many(
                message.content.to_a.map { |entry| content_from_user(entry.as(Crig::Completion::UserContent)) }
              ),
            )
          in .assistant?
            content = message.content.to_a.flat_map do |entry|
              anthropic_content_from_assistant_content(entry.as(Crig::Completion::AssistantContent))
            end
            new(Role::Assistant, Crig::OneOrMany(Content).many(content) || raise Crig::Completion::MessageError.new("Assistant message did not contain Anthropic-compatible content"))
          in .system?
            text = message.rag_text || ""
            new(Role::System, Crig::OneOrMany(Content).one(Content.text(text)))
          end
        end

        def to_core_message : Crig::Completion::Message
          case @role
          in .user?
            Crig::Completion::Message.new(
              Crig::Completion::Message::Role::User,
              Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).many(
                @content.to_a.map { |entry| self.class.user_content_to_core(entry).as(Crig::Completion::UserContent | Crig::Completion::AssistantContent) }
              ),
            )
          in .assistant?
            Crig::Completion::Message.new(
              Crig::Completion::Message::Role::Assistant,
              Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).many(
                @content.to_a.map { |entry| entry.to_core_assistant_content.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent) }
              ),
            )
          in .system?
            Crig::Completion::Message.system(
              @content.to_a.compact_map { |entry| entry.text if entry.kind.text? }.join
            )
          end
        end

        def to_json(json : JSON::Builder) : Nil
          json.object do
            json.field "role", @role.to_wire
            json.field "content" do
              if @content.size == 1 && @content.first.kind.text? && @content.first.cache_control.nil? && @content.first.citations.try(&.empty?) != false
                json.string(@content.first.text || "")
              else
                json.array { @content.each(&.to_json(json)) }
              end
            end
          end
        end

        # ameba:disable Metrics/CyclomaticComplexity
        def self.content_from_user(content : Crig::Completion::UserContent) : Content
          case content.kind
          in .text?
            Content.text(content.text.try(&.text) || "")
          in .tool_result?
            tool_result = content.tool_result || raise Crig::Completion::MessageError.new("Missing tool result content")
            Content.tool_result(
              tool_result.id,
              Crig::OneOrMany(ToolResultContent).many(
                tool_result.content.to_a.map do |entry|
                  case entry.kind
                  in .text?
                    ToolResultContent.text(entry.text.try(&.text) || "")
                  in .image?
                    image = entry.image || raise Crig::Completion::MessageError.new("Missing tool result image")
                    data = image.data.string_value
                    if image.data.kind.base64?
                      media_type = image.media_type || raise Crig::Completion::MessageError.new("Image media type is required")
                      ToolResultContent.image(ImageSource.base64(data || "", ImageFormat.from_core(media_type)))
                    else
                      raise Crig::Completion::MessageError.new("Only base64 strings can be used with the Anthropic API")
                    end
                  in .json?
                    ToolResultContent.text(entry.json_value.try(&.to_json) || "{}")
                    image = entry.image || raise Crig::Completion::MessageError.new("Missing tool result image")
                    data = image.data.string_value
                    if image.data.kind.base64?
                      media_type = image.media_type || raise Crig::Completion::MessageError.new("Image media type is required")
                      ToolResultContent.image(ImageSource.base64(data || "", ImageFormat.from_core(media_type)))
                    else
                      raise Crig::Completion::MessageError.new("Only base64 strings can be used with the Anthropic API")
                    end
                  end
                end
              ),
            )
          in .image?
            image = content.image || raise Crig::Completion::MessageError.new("Missing image content")
            source = if image.data.kind.base64?
                       media_type = image.media_type || raise Crig::Completion::MessageError.new("Image media type is required for Claude API")
                       ImageSource.base64(image.data.string_value || "", ImageFormat.from_core(media_type))
                     elsif image.data.kind.url?
                       ImageSource.url(image.data.string_value || "")
                     elsif image.data.kind.unknown?
                       raise Crig::Completion::MessageError.new("Image content has no body")
                     else
                       raise Crig::Completion::MessageError.new("Unsupported document type: #{image.data.kind}")
                     end
            Content.image(source)
          in .document?
            document = content.document || raise Crig::Completion::MessageError.new("Missing document content")
            title = document.additional_params.try(&.[]?("title")).try(&.as_s?)
            context = document.additional_params.try(&.[]?("context")).try(&.as_s?)
            citations_enabled = document.additional_params.try(&.[]?("citations")).try(&.as_h?).try(&.[]?("enabled")).try(&.as_bool?)
            source = if document.data.kind.file_id?
                       DocumentSource.file(document.data.string_value || "")
                     else
                       # A url-backed document carries no media-type field and the
                       # URL source is defined for PDFs, so the source alone is a
                       # PDF; without either, the document states no type at all.
                       media_type = document.media_type
                       if media_type.nil?
                         if document.data.kind.url?
                           media_type = Crig::Completion::DocumentMediaType::PDF
                         else
                           raise Crig::Completion::MessageError.new("Document media type is required")
                         end
                       end

                       if media_type.pdf?
                         if document.data.kind.url?
                           DocumentSource.url(document.data.string_value || "")
                         elsif document.data.kind.base64? || document.data.kind.string?
                           DocumentSource.base64(document.data.string_value || "", DocumentFormat::PDF)
                         else
                           raise Crig::Completion::MessageError.new("Only base64 encoded data or URLs are supported for PDF documents")
                         end
                       elsif media_type.txt?
                         if document.data.kind.base64? || document.data.kind.string?
                           DocumentSource.text(document.data.string_value || "")
                         else
                           raise Crig::Completion::MessageError.new("Only string or base64 data is supported for plain text documents")
                         end
                       else
                         raise Crig::Completion::MessageError.new("Anthropic only supports PDF and plain text documents, got: #{Crig::Completion::MimeType.document_to_mime_type(media_type)}")
                       end
                     end
            Content.new(
              Content::Kind::Document,
              source: source,
              document_title: title,
              document_context: context,
              document_citations_enabled: citations_enabled,
            )
          in .audio?
            raise Crig::Completion::MessageError.new("Audio is not supported in Anthropic")
          in .video?
            raise Crig::Completion::MessageError.new("Video is not supported in Anthropic")
          end
        end

        # ameba:enable Metrics/CyclomaticComplexity

        # ameba:disable Metrics/CyclomaticComplexity
        def self.user_content_to_core(content : Content) : Crig::Completion::UserContent
          if content.kind.text?
            Crig::Completion::UserContent.text(content.text || "")
          elsif content.kind.tool_result?
            Crig::Completion::UserContent.tool_result(
              content.tool_use_id || "",
              Crig::OneOrMany(Crig::Completion::ToolResultContent).many(
                (content.tool_result_content || raise Crig::Completion::MessageError.new("Missing tool result content")).to_a.map(&.to_core)
              ),
            )
          elsif content.kind.image?
            source = content.source.as(ImageSource)
            case source.kind
            in .base64?
              Crig::Completion::UserContent.image_base64(source.data || "", source.media_type.as(ImageFormat).to_core, nil)
            in .url?
              Crig::Completion::UserContent.image_url(source.url || "", nil, nil)
            end
          elsif content.kind.document?
            source = content.source.as(DocumentSource)
            additional_params = content.document_additional_params
            case source.kind
            in .base64?
              Crig::Completion::UserContent.new(
                Crig::Completion::UserContent::Kind::Document,
                document: Crig::Completion::Document.new(Crig::Completion::DocumentSourceKind.base64(source.data || ""), Crig::Completion::DocumentMediaType::PDF, additional_params),
              )
            in .text?
              Crig::Completion::UserContent.new(
                Crig::Completion::UserContent::Kind::Document,
                document: Crig::Completion::Document.new(Crig::Completion::DocumentSourceKind.string(source.data || ""), Crig::Completion::DocumentMediaType::TXT, additional_params),
              )
            in .url?
              Crig::Completion::UserContent.new(
                Crig::Completion::UserContent::Kind::Document,
                document: Crig::Completion::Document.new(Crig::Completion::DocumentSourceKind.url(source.url || ""), nil, additional_params),
              )
            in .file?
              Crig::Completion::UserContent.new(
                Crig::Completion::UserContent::Kind::Document,
                document: Crig::Completion::Document.new(Crig::Completion::DocumentSourceKind.file_id(source.file_id || ""), nil, additional_params),
              )
            end
          else
            raise Crig::Completion::MessageError.new("Unsupported content type for User role")
          end
        end

        # ameba:enable Metrics/CyclomaticComplexity

        # ameba:disable Metrics/CyclomaticComplexity
        def self.anthropic_content_from_assistant_content(content : Crig::Completion::AssistantContent) : Array(Content)
          case content.kind
          in .text?
            text = content.text || raise Crig::Completion::MessageError.new("Missing assistant text")
            if raw_content = text.additional_params.try(&.[]?(ANTHROPIC_RAW_CONTENT_KEY))
              return [Content.from_json_value(raw_content)]
            end
            [Content.text(text.text, citations: citations_from_text(text))]
          in .image?
            raise Crig::Completion::MessageError.new("Anthropic currently doesn't support images.")
          in .tool_call?
            tool_call = content.tool_call || raise Crig::Completion::MessageError.new("Missing assistant tool call")
            [Content.tool_use(tool_call.id, tool_call.function.name, ::Crig::Providers::Anthropic.coerce_tool_input(tool_call.function.arguments))]
          in .reasoning?
            # Only reasoning this dialect issued is replayed here; reasoning
            # sealed to another service (or left unsealed) is dropped.
            issuer = content.reasoning_issuer
            return [] of Content unless issuer && Crig::Completion::Issuer.new(Crig::Providers::Anthropic::ISSUER).accepts(issuer)

            reasoning = content.reasoning || raise Crig::Completion::MessageError.new("Missing reasoning content")
            converted = [] of Content
            reasoning.content.each do |block|
              case block.kind
              in .text?
                converted << Content.thinking(block.text || "", block.signature)
              in .summary?
                converted << Content.thinking(block.summary || "")
              in .redacted?, .encrypted?
                converted << Content.redacted_thinking(block.data || "")
              end
            end
            raise Crig::Completion::MessageError.new("Cannot convert empty reasoning content to Anthropic format") if converted.empty?
            converted
          in .opaque?
            raise Crig::EncodeError.request("Opaque assistant content requires target-aware history replay")
          end
        end

        # ameba:enable Metrics/CyclomaticComplexity

        private def self.citations_from_text(text : Crig::Completion::Text) : Array(Citation)?
          params = text.additional_params
          return unless params

          fields = params.as_h?
          return unless fields

          citations = fields["citations"]?
          return unless citations

          values = citations.as_a? || raise Crig::Completion::MessageError.new("Text `additional_params.citations` is not valid Anthropic citations")
          values.map do |citation|
            Citation.from_json(citation.to_json)
          rescue JSON::ParseException | Crig::Completion::MessageError
            raise Crig::Completion::MessageError.new("Text `additional_params.citations` is not valid Anthropic citations")
          end
        end
      end

      struct ToolDefinition
        getter name : String
        getter description : String?
        getter input_schema : JSON::Any
        getter cache_control : CacheControl?
        getter? strict : Bool

        def initialize(@name : String, @input_schema : JSON::Any, @description : String? = nil, @cache_control : CacheControl? = nil, @strict : Bool = false)
        end

        def to_json(json : JSON::Builder) : Nil
          json.object do
            json.field "name", @name
            json.field "description", @description unless @description.nil?
            json.field "input_schema" { @input_schema.to_json(json) }
            json.field "strict", true if @strict
            json.field "cache_control" { @cache_control.not_nil!.to_json(json) } if @cache_control # ameba:disable Lint/NotNil
          end
        end

        def to_json_value : JSON::Any
          JSON.parse(to_json_build)
        end

        def with_cache_control(cache_control : CacheControl?) : self
          self.class.new(@name, @input_schema, @description, cache_control, @strict)
        end

        private def to_json_build : String
          JSON.build do |json|
            to_json(json)
          end
        end
      end

      struct Metadata
        getter user_id : String?

        def initialize(@user_id : String? = nil)
        end
      end

      struct ToolChoice
        enum Kind
          Auto
          Any
          None
          Tool
        end

        getter kind : Kind
        getter name : String?

        def initialize(@kind : Kind, @name : String? = nil)
        end

        def self.auto : self
          new(Kind::Auto)
        end

        def self.any : self
          new(Kind::Any)
        end

        def self.none : self
          new(Kind::None)
        end

        def self.tool(name : String) : self
          new(Kind::Tool, name)
        end

        def self.from_core(value : Crig::Completion::ToolChoice) : self
          case value.kind
          in .auto?
            auto
          in .none?
            none
          in .required?
            any
          in .specific?
            if value.function_names.size != 1
              raise Crig::EncodeError.request("Only one tool may be specified to be used by Claude")
            end
            tool(value.function_names.first)
          end
        end

        def to_json(json : JSON::Builder) : Nil
          json.object do
            case @kind
            when Kind::Auto
              json.field "type", "auto"
            when Kind::Any
              json.field "type", "any"
            when Kind::None
              json.field "type", "none"
            when Kind::Tool
              json.field "type", "tool"
              json.field "name", (@name || raise Crig::EncodeError.request("Missing Anthropic tool choice name"))
            end
          end
        end
      end

      # Models whose published synchronous output limit is 128K tokens
      # (upstream #2530). `claude-sonnet-4-6` is 128K, not 64K.
      OUTPUT_128K = [
        CLAUDE_FABLE_5_1,
        CLAUDE_FABLE_5,
        CLAUDE_OPUS_5_5,
        CLAUDE_OPUS_5,
        CLAUDE_SONNET_5_5,
        CLAUDE_SONNET_5,
        CLAUDE_OPUS_4_8,
        CLAUDE_OPUS_4_7,
        CLAUDE_OPUS_4_6,
        CLAUDE_SONNET_4_6,
      ]

      def self.calculate_max_tokens(model : String) : Int64?
        if OUTPUT_128K.any? { |id| model_matches?(model, id) }
          128_000_i64
        elsif model.starts_with?("claude-opus-4") || model.starts_with?("claude-sonnet-4") || model.starts_with?("claude-haiku-4-5")
          64_000_i64
        elsif model.starts_with?("claude-3-7-sonnet")
          64_000_i64
        elsif model.starts_with?("claude-3-5-sonnet") || model.starts_with?("claude-3-5-haiku")
          8_192_i64
        elsif model.starts_with?("claude-3-opus") || model.starts_with?("claude-3-sonnet") || model.starts_with?("claude-3-haiku")
          4_096_i64
        end
      end

      # The `max_tokens` Anthropic's published per-model output limits give
      # `model`, or nil when the model is not one of them (upstream
      # `providers/anthropic/completion.rs::default_max_tokens_for_model`,
      # #2548). A Messages-format dialect defaults through this; the legacy
      # client still defaults through `calculate_max_tokens`.
      def self.default_max_tokens_for_model(model : String) : Int32?
        if OUTPUT_128K.any? { |id| model_matches?(model, id) }
          128_000
        elsif model.starts_with?("claude-opus-4") || model.starts_with?("claude-sonnet-4") || model.starts_with?("claude-haiku-4-5")
          64_000
        end
      end

      # Whether `model` is `id` or one of its dated snapshots (`<id>-YYYYMMDD`),
      # and not a later model whose ID merely starts with `id`.
      def self.model_matches?(model : String, id : String) : Bool
        rest = model.starts_with?(id) ? model[id.size..] : nil
        !rest.nil? && (rest.empty? || rest.starts_with?("-20"))
      end

      # The catalog entry of Anthropic's `model`, or of the model a snapshot
      # names (upstream `providers/anthropic/completion.rs::spec`). A model the
      # catalog does not list is nil.
      def self.spec(model : String) : Catalog::ModelSpec?
        Catalog::Catalog.lookup_snapshot(Wire::Dialects::ANTHROPIC.name, model)
      end

      # The catalog entry of the Claude `model`, however the serving API spells
      # it: direct (`claude-opus-5-5`), through a gateway
      # (`anthropic/claude-opus-5.5`) or through a cloud vendor
      # (`us.anthropic.claude-opus-5-5-v1:0`), or one of its dated snapshots.
      # Its sampling and reasoning are read through this one spelling rule on
      # every wire that serves Claude (upstream `claude_spec`).
      def self.claude_spec(model : String) : Catalog::ModelSpec?
        served = model.rpartition("anthropic.")[2] || model
        served = served.lchop("anthropic/")
        served = served.split("-v1:").first
        spec(served.gsub('.', '-'))
      end

      def self.calculate_max_tokens_custom(model : String) : Int64
        calculate_max_tokens(model) || 2_048_i64
      end

      def self.finish_reason_from_stop_reason(reason : String?) : Crig::Completion::FinishReason?
        reason.try do |value|
          case value
          when "end_turn", "stop_sequence"
            Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Stop)
          when "max_tokens"
            Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Length)
          when "tool_use"
            Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::ToolCalls)
          when "refusal"
            Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::ContentFilter)
          else
            Crig::Completion::FinishReason.from_wire(value)
          end
        end
      end

      def self.sanitize_schema(schema : JSON::Any) : JSON::Any
        sanitize_schema_value(schema)
      end

      # Anthropic strict tool inputs retain declared optional properties, unlike
      # structured output schemas where every property becomes required. The
      # constrained decoder accepts a smaller JSON Schema subset, so unsupported
      # validation keywords are retained as description guidance.
      def self.sanitize_strict_tool_schema(schema : JSON::Any) : JSON::Any
        transform_strict_tool_schema(schema)
      end

      # ameba:disable Metrics/CyclomaticComplexity
      private def self.transform_strict_tool_schema(schema : JSON::Any) : JSON::Any
        source = schema.as_h?
        return schema unless source

        source = source.dup
        strict = {} of String => JSON::Any

        {"$defs", "definitions"}.each do |key|
          definitions = source.delete(key)
          next unless definitions
          if entries = definitions.as_h?
            strict[key] = JSON::Any.new(entries.transform_values { |value| transform_strict_tool_schema(value) })
          else
            strict[key] = definitions
          end
        end

        if reference = source.delete("$ref")
          strict["$ref"] = reference
          return JSON.parse(strict.to_json)
        end

        schema_type = source.delete("type")
        has_properties = source.has_key?("properties")
        is_object = schema_type.try(&.as_s?) == "object" || has_properties
        is_string = schema_type.try(&.as_s?) == "string"
        is_array = schema_type.try(&.as_s?) == "array"
        strict["type"] = schema_type if schema_type
        strict["type"] = JSON::Any.new("object") if has_properties && schema_type.nil?

        {"enum", "const", "title"}.each do |key|
          value = source.delete(key)
          strict[key] = value if value
        end
        description = source.delete("description").try(&.as_s?)

        if is_object
          properties = source.delete("properties")
          strict["properties"] = if entries = properties.try(&.as_h?)
                                   JSON::Any.new(entries.transform_values { |value| transform_strict_tool_schema(value) })
                                 else
                                   JSON::Any.new({} of String => JSON::Any)
                                 end
          source.delete("additionalProperties")
          strict["additionalProperties"] = JSON::Any.new(false)
          required = source.delete("required")
          strict["required"] = required if required && required.as_a?
        end

        if is_string
          format = source.delete("format")
          if format.try(&.as_s?).try { |value| {"date-time", "time", "date", "duration", "email", "hostname", "uri", "ipv4", "ipv6", "uuid"}.includes?(value) }
            strict["format"] = format if format
          end
        end

        if is_array
          items = source.delete("items")
          strict["items"] = transform_strict_tool_schema(items) if items
        end

        source.delete("additionalProperties") if !is_object
        if source.empty?
          strict["description"] = JSON::Any.new(description) if description
        else
          hints = source.map { |key, value| "#{key}: #{value.as_s? || value.to_json}" }.join(", ")
          suffix = "{#{hints}}"
          strict["description"] = JSON::Any.new(description ? "#{description}\n\n#{suffix}" : suffix)
        end

        JSON.parse(strict.to_json)
      end

      # ameba:enable Metrics/CyclomaticComplexity

      private def self.sanitize_schema_value(schema : JSON::Any) : JSON::Any
        object = schema.as_h?
        return schema unless object

        sanitized = object.dup
        ensure_object_restrictions!(sanitized)
        remove_numeric_constraints!(sanitized)
        sanitize_defs!(sanitized)
        sanitize_properties!(sanitized)
        sanitize_items!(sanitized)
        sanitize_variants!(sanitized)
        JSON.parse(sanitized.to_json)
      end

      private def self.ensure_object_restrictions!(schema : Hash(String, JSON::Any)) : Nil
        is_object_schema = schema["type"]?.try(&.as_s?) == "object" || schema.has_key?("properties")
        if is_object_schema && !schema.has_key?("additionalProperties")
          schema["additionalProperties"] = JSON::Any.new(false)
        end

        properties = schema["properties"]?.try(&.as_h?)
        return unless properties

        required = properties.keys.map { |key| JSON::Any.new(key) }
        schema["required"] = JSON::Any.new(required)
      end

      private def self.remove_numeric_constraints!(schema : Hash(String, JSON::Any)) : Nil
        type = schema["type"]?.try(&.as_s?)
        return unless {"integer", "number"}.includes?(type)

        {"minimum", "maximum", "exclusiveMinimum", "exclusiveMaximum", "multipleOf"}.each do |key|
          schema.delete(key)
        end
      end

      private def self.sanitize_defs!(schema : Hash(String, JSON::Any)) : Nil
        defs = schema["$defs"]?.try(&.as_h?)
        return unless defs

        defs.each do |key, value|
          defs[key] = sanitize_schema_value(value)
        end
      end

      private def self.sanitize_properties!(schema : Hash(String, JSON::Any)) : Nil
        properties = schema["properties"]?.try(&.as_h?)
        return unless properties

        properties.each do |key, value|
          properties[key] = sanitize_schema_value(value)
        end
      end

      private def self.sanitize_items!(schema : Hash(String, JSON::Any)) : Nil
        items = schema["items"]?
        return unless items

        schema["items"] = sanitize_schema_value(items)
      end

      private def self.sanitize_variants!(schema : Hash(String, JSON::Any)) : Nil
        {"anyOf", "oneOf", "allOf"}.each do |key|
          variants = schema[key]?.try(&.as_a?)
          next unless variants

          schema[key] = JSON::Any.new(variants.map { |variant| sanitize_schema_value(variant) })
        end
      end

      struct OutputFormat
        getter schema : JSON::Any

        def initialize(@schema : JSON::Any)
        end

        def to_json(json : JSON::Builder) : Nil
          json.object do
            json.field "type", "json_schema"
            json.field "schema" { @schema.to_json(json) }
          end
        end
      end

      struct OutputConfig
        getter format : OutputFormat

        def initialize(@format : OutputFormat)
        end

        def to_json(json : JSON::Builder) : Nil
          json.object do
            json.field "format" { @format.to_json(json) }
          end
        end
      end

      # Models that accept `role: "system"` inside `messages` (upstream #2530).
      # Claude Sonnet 5 does not.
      MID_CONVERSATION_SYSTEM = [
        CLAUDE_FABLE_5_1,
        CLAUDE_FABLE_5,
        CLAUDE_OPUS_5_5,
        CLAUDE_OPUS_5,
        CLAUDE_SONNET_5_5,
        CLAUDE_OPUS_4_8,
      ]

      def self.supports_mid_conversation_system_messages?(model : String) : Bool
        MID_CONVERSATION_SYSTEM.any? { |id| model_matches?(model, id) }
      end

      # Models that answer a forced `tool_choice` (`any` or `tool`) with a 400,
      # per their what's-new pages (upstream #2632).
      REJECTS_FORCED_TOOL_CHOICE = [
        CLAUDE_OPUS_5_5,
        CLAUDE_SONNET_5_5,
        CLAUDE_FABLE_5_1,
      ]

      def self.rejects_forced_tool_choice?(model : String) : Bool
        REJECTS_FORCED_TOOL_CHOICE.any? { |id| model_matches?(model, id) }
      end

      def self.split_system_messages_from_history(history : Array(Crig::Completion::Message), preserve_mid_conversation : Bool) : Tuple(Array(String), Array(Crig::Completion::Message))
        system_texts = [] of String
        chat = [] of Crig::Completion::Message
        deferred = [] of String

        history.each_with_index do |msg, index|
          if msg.role.system?
            text = msg.rag_text
            next unless text
            if preserve_mid_conversation
              if valid_mid_conversation_system_message?(history, index)
                chat << msg
                next
              end
              if index > 0 && next_system_message_slot(history, index)
                deferred << text
                next
              end
            end
            system_texts << text
          else
            chat << msg
            if !deferred.empty? && system_message_slot?(history, index)
              chat << Crig::Completion::Message.system(deferred.join("\n\n"))
              deferred.clear
            end
          end
        end

        {system_texts, chat}
      end

      # The first index after `index` a misplaced system message can follow.
      private def self.next_system_message_slot(history : Array(Crig::Completion::Message), index : Int32) : Int32?
        ((index + 1)...history.size).each do |slot|
          return slot if system_message_slot?(history, slot)
        end
        nil
      end

      # Whether a system message may sit right after `history[index]`: it is a
      # user turn, and what follows is the end of the array or an assistant
      # turn (upstream #2632).
      private def self.system_message_slot?(history : Array(Crig::Completion::Message), index : Int32) : Bool
        return false unless index < history.size
        return false unless history[index].role.user?

        index + 1 >= history.size || history[index + 1].role.assistant?
      end

      private def self.valid_mid_conversation_system_message?(history : Array(Crig::Completion::Message), index : Int32) : Bool
        follows_valid_turn = index > 0 &&
                             (history[index - 1].role.user? || assistant_ends_in_server_tool_block?(history[index - 1]))
        is_last_or_precedes_assistant = index + 1 >= history.size || history[index + 1].role.assistant?
        follows_valid_turn && is_last_or_precedes_assistant
      end

      private def self.assistant_ends_in_server_tool_block?(message : Crig::Completion::Message) : Bool
        return false unless message.role.assistant?

        assistant_content = message.content.to_a.last?.try(&.as?(Crig::Completion::AssistantContent))
        text = assistant_content.try(&.text)
        return false unless text

        raw_type = text.additional_params.try do |params|
          params[ANTHROPIC_RAW_CONTENT_KEY]?.try(&.["type"]?).try(&.as_s?)
        end
        return false unless raw_type

        ["server_tool_use", "web_search_tool_result", "code_execution_tool_result"].includes?(raw_type)
      end

      struct AnthropicCompletionRequest
        getter model : String
        getter messages : Array(Message)
        getter max_tokens : Int64
        getter system : Array(SystemContent)
        getter temperature : Float64?
        getter tool_choice : ToolChoice?
        getter tools : Array(ToolDefinition)
        getter output_config : OutputConfig?
        getter cache_control : CacheControl?
        getter additional_params : JSON::Any?

        def initialize(
          @model : String,
          @messages : Array(Message),
          @max_tokens : Int64,
          @system : Array(SystemContent) = [] of SystemContent,
          @temperature : Float64? = nil,
          @tool_choice : ToolChoice? = nil,
          @tools : Array(ToolDefinition) = [] of ToolDefinition,
          @output_config : OutputConfig? = nil,
          @cache_control : CacheControl? = nil,
          @additional_params : JSON::Any? = nil,
        )
        end

        def self.from_params(params : AnthropicRequestParams) : self
          # Only reasoning this dialect issued is replayed here.
          req = params.request.replayable_to([Crig::Completion::Issuer.new(Crig::Providers::Anthropic::ISSUER)])
          max_tokens = req.max_tokens || raise Crig::EncodeError.request("`max_tokens` must be set for Anthropic")

          preserve_mid_conversation = Anthropic.supports_mid_conversation_system_messages?(params.model)
          history_system_messages, chat_messages = Anthropic.split_system_messages_from_history(req.chat_history, preserve_mid_conversation)

          full_history = [] of Crig::Completion::Message
          if docs = req.normalized_documents
            full_history << docs
          end
          chat_messages.each { |entry| full_history << entry }

          messages = full_history.map { |entry| Message.from_core_message(entry) }
          tools = req.tools.map do |tool|
            schema = params.strict_tools? ? Anthropic.sanitize_strict_tool_schema(tool.parameters) : tool.parameters
            ToolDefinition.new(tool.name.to_s, schema, tool.description, strict: params.strict_tools?)
          end

          additional_params = req.additional_params
          unless additional_params.nil? || additional_params.as_h?
            raise Crig::EncodeError.request("Anthropic additional_params must be a JSON object")
          end
          additional_fields = additional_params.try(&.as_h?.try(&.dup)) || {} of String => JSON::Any
          # A raw top-level marker is the top-level marker: with the automatic-caching
          # knobs deleted (v0.44 §12.1) there is no typed TTL for it to conflict
          # with, and `GenerationOptions::cache` ranks below it.
          cache_control = additional_fields.delete("cache_control").try { |value| CacheControl.from_json_value(value) }

          system = if preamble = req.preamble
                     contents = preamble.empty? ? [] of SystemContent : [SystemContent.text(preamble)]
                     contents + history_system_messages.map { |text| SystemContent.text(text) }
                   else
                     history_system_messages.map { |text| SystemContent.text(text) }
                   end

          if params.prompt_caching? || params.static_prefix_cache_ttl
            Anthropic.apply_cache_control(
              system,
              messages,
              tools,
              cache_control,
              additional_fields["tools"]?.try(&.as_a?),
              prompt_caching: params.prompt_caching?,
              static_prefix_cache_ttl: params.static_prefix_cache_ttl,
            )
          end
          additional_params = additional_fields.empty? ? nil : JSON.parse(additional_fields.to_json)

          output_config = req.output_schema.try do |schema|
            OutputConfig.new(OutputFormat.new(Anthropic.sanitize_schema(schema)))
          end

          tool_choice = req.tool_choice.try { |choice| ToolChoice.from_core(choice) }

          new(
            params.model,
            messages,
            max_tokens,
            system,
            req.temperature,
            tool_choice,
            tools,
            output_config,
            cache_control,
            additional_params,
          )
        end

        # ameba:enable Metrics/CyclomaticComplexity

        def to_json_value : JSON::Any
          payload = Crig::Providers::OpenAI.build_json_any do |json|
            json.object do
              json.field "model", @model
              json.field "messages" do
                json.array { @messages.each(&.to_json(json)) }
              end
              json.field "max_tokens", @max_tokens
              unless @system.empty?
                json.field "system" do
                  json.array { @system.each(&.to_json(json)) }
                end
              end
              json.field "temperature", @temperature unless @temperature.nil?
              if choice = @tool_choice
                json.field "tool_choice" { choice.to_json(json) }
              end
              unless @tools.empty?
                json.field "tools" do
                  json.array { @tools.each(&.to_json(json)) }
                end
              end
              if output_config = @output_config
                json.field "output_config" { output_config.to_json(json) }
              end
              if cache_control = @cache_control
                json.field "cache_control" { cache_control.to_json(json) }
              end
            end
          end

          if additional_params = @additional_params
            merged = Crig::Providers::OpenAI.merge_json_hashes(payload.as_h, additional_params.as_h)
            if provider_tools = additional_params["tools"]?.try(&.as_a?)
              merged["tools"] = JSON::Any.new((payload["tools"]?.try(&.as_a?) || [] of JSON::Any) + provider_tools)
            end
            JSON.parse(merged.to_json)
          else
            payload
          end
        end
      end

      struct Usage
        include JSON::Serializable
        include Crig::Completion::GetTokenUsage

        struct CacheCreation
          include JSON::Serializable

          getter ephemeral_5m_input_tokens : Int64 = 0_i64
          getter ephemeral_1h_input_tokens : Int64 = 0_i64

          def initialize(@ephemeral_5m_input_tokens : Int64 = 0_i64, @ephemeral_1h_input_tokens : Int64 = 0_i64)
          end
        end

        struct OutputTokensDetails
          include JSON::Serializable

          getter thinking_tokens : Int64

          def initialize(@thinking_tokens : Int64 = 0_i64)
          end
        end

        getter input_tokens : Int64
        getter cache_read_input_tokens : Int64?
        getter cache_creation_input_tokens : Int64?
        getter cache_creation : CacheCreation?
        getter output_tokens : Int64
        getter output_tokens_details : OutputTokensDetails?

        def initialize(@input_tokens : Int64, @output_tokens : Int64, @cache_read_input_tokens : Int64? = nil, @cache_creation_input_tokens : Int64? = nil, @cache_creation : CacheCreation? = nil, @output_tokens_details : OutputTokensDetails? = nil)
        end

        def token_usage : Crig::Completion::Usage?
          input = @input_tokens + (@cache_creation_input_tokens || 0_i64) + (@cache_read_input_tokens || 0_i64)
          Crig::Completion::Usage.new(
            input_tokens: input,
            output_tokens: @output_tokens,
            total_tokens: input + @output_tokens,
            cached_input_tokens: @cache_read_input_tokens || 0_i64,
            cache_creation_input_tokens: @cache_creation_input_tokens || 0_i64,
            reasoning_tokens: @output_tokens_details.try(&.thinking_tokens) || 0_i64,
          )
        end
      end

      struct CompletionResponse
        getter content : Array(Content)
        getter id : String
        getter model : String
        getter role : String
        getter stop_reason : String?
        getter stop_sequence : String?
        getter usage : Usage

        def initialize(
          @content : Array(Content),
          @id : String,
          @model : String,
          @role : String,
          @usage : Usage,
          @stop_reason : String? = nil,
          @stop_sequence : String? = nil,
        )
        end

        def self.from_json_value(value : JSON::Any) : self
          hash = value.as_h
          new(
            hash["content"].as_a.map { |entry| Content.from_json_value(entry) },
            hash["id"].as_s,
            hash["model"].as_s,
            hash["role"].as_s,
            Usage.from_json(hash["usage"].to_json),
            hash["stop_reason"]?.try(&.as_s?),
            hash["stop_sequence"]?.try(&.as_s?),
          )
        end

        private EMPTY_RESPONSE_ERROR = "Response contained no message or tool call (empty)"

        def to_crig_response : Crig::Completion::CompletionResponse(self)
          converted = @content.map(&.to_core_assistant_content)
          choice = if converted.empty?
                     if @stop_reason == "end_turn" || (@stop_reason == "stop_sequence" && !@stop_sequence.nil?)
                       [] of Crig::Completion::AssistantContent
                     else
                       raise Crig::ProviderError.response(EMPTY_RESPONSE_ERROR)
                     end
                   else
                     converted
                   end
          usage = token_usage || Crig::Completion::Usage.new
          Crig::Completion::CompletionResponse(self).new(
            choice,
            usage,
            self,
            message_id: @id,
            model: @model,
            finish_reason: Anthropic.finish_reason_from_stop_reason(@stop_reason),
            provider: "anthropic",
          )
        end

        delegate token_usage, to: @usage
      end

      # Mark the cache breakpoints a request asked for: the static prefix (the
      # last tool and the system block), the conversation tail under manual
      # caching, or both.
      def self.apply_cache_control(
        system : Array(SystemContent),
        messages : Array(Message),
        tools : Array(ToolDefinition) = [] of ToolDefinition,
        top_level_cache_control : CacheControl? = nil,
        provider_tools : Array(JSON::Any)? = nil,
        prompt_caching : Bool = true,
        static_prefix_cache_ttl : CacheTtl? = nil,
      ) : Nil
        # Anthropic requires one-hour markers to precede five-minute ones, and
        # the static prefix precedes the conversation tail.
        if static_prefix_cache_ttl.try(&.five_minutes?) &&
           top_level_cache_control.try(&.ttl).try(&.one_hour?)
          raise Crig::EncodeError.request(
            "`with_static_prefix_cache_ttl(CacheTtl::FiveMinutes)` conflicts with the 1-hour " \
            "top-level cache TTL (a raw top-level " \
            "`cache_control`): Anthropic requires 1h markers to precede 5-minute ones, and the " \
            "static prefix precedes the conversation tail")
        end

        tail_control = top_level_cache_control || CacheControl.ephemeral
        # A static-prefix TTL outranks the top-level one on the prefix, so the
        # two halves of the conversation can live for different lifetimes.
        prefix_control = static_prefix_cache_ttl.try { |ttl| CacheControl.new(CacheControl::Kind::Ephemeral, ttl) } ||
                         tail_control

        apply_prefix_cache_control(system, tools, provider_tools, prefix_control) if prompt_caching || static_prefix_cache_ttl
        return unless prompt_caching

        # A top-level breakpoint owns the tail, so the messages are only
        # cleared of their own markers.
        apply_tail_cache_control(messages, tail_control, mark: top_level_cache_control.nil?)
      end

      # The prefix's breakpoints: the last tool (a provider tool when the request
      # carries one) and the last system block.
      private def self.apply_prefix_cache_control(
        system : Array(SystemContent),
        tools : Array(ToolDefinition),
        provider_tools : Array(JSON::Any)?,
        cache_control : CacheControl,
      ) : Nil
        if provider_tools && !provider_tools.empty?
          tool_index = provider_tools.size - 1
          tool = provider_tools[tool_index].as_h?.try(&.dup)
          if tool && !tool.has_key?("cache_control")
            tool["cache_control"] = JSON.parse(cache_control.to_json)
            provider_tools[tool_index] = JSON.parse(tool.to_json)
          end
        elsif !tools.empty?
          tool_index = tools.size - 1
          tools[tool_index] = tools[tool_index].with_cache_control(cache_control)
        end

        unless system.empty?
          system_index = system.size - 1
          last_system = system[system_index]
          last_system.cache_control = cache_control
          system[system_index] = last_system
        end
      end

      # The conversation tail's breakpoint, under manual caching only: every
      # message's marker is cleared first, and the last content block of the
      # last message is marked unless a top-level breakpoint owns the tail.
      private def self.apply_tail_cache_control(
        messages : Array(Message),
        cache_control : CacheControl,
        mark : Bool,
      ) : Nil
        messages.each_with_index do |message, index|
          cleared_content = message.content.to_a.map do |content|
            updated = content
            updated.cache_control = nil
            updated
          end

          messages[index] = Message.new(message.role, Crig::OneOrMany(Content).many(cleared_content))
        end

        return if messages.empty? || !mark

        message_index = messages.size - 1
        last_message = messages[message_index]
        content = last_message.content.to_a
        last_content = content.pop
        last_content.cache_control = cache_control
        content << last_content
        messages[message_index] = Message.new(last_message.role, Crig::OneOrMany(Content).many(content))
      end

      struct SystemContent
        enum Kind
          Text
        end

        getter kind : Kind
        getter text : String
        property cache_control : CacheControl?

        def initialize(@text : String, @cache_control : CacheControl? = nil)
          @kind = Kind::Text
        end

        def self.text(text : String, cache_control : CacheControl? = nil) : self
          new(text, cache_control)
        end

        def to_json(json : JSON::Builder) : Nil
          json.object do
            json.field "type", "text"
            json.field "text", @text
            if cache = @cache_control
              json.field "cache_control" { cache.to_json(json) }
            end
          end
        end
      end

      struct CompletionModel
        include Crig::Completion::CompletionModel

        getter client : Client
        getter model : String
        getter default_max_tokens : Int64?
        getter? prompt_caching : Bool
        getter? strict_tools : Bool

        def initialize(@client : Client, @model : String, @default_max_tokens : Int64? = nil, @prompt_caching : Bool = false, @strict_tools : Bool = false)
          @default_max_tokens ||= Anthropic.calculate_max_tokens(@model)
        end

        def self.make(client : Client, model : String) : self
          new(client, model)
        end

        def self.with_model(client : Client, model : String) : self
          new(client, model, Anthropic.calculate_max_tokens_custom(model))
        end

        # Mark the conversation tail's breakpoint (v0.44 §12.1 keeps this door;
        # `GenerationOptions::cache` replaced the automatic-caching knobs).
        def with_prompt_caching : self
          self.class.new(@client, @model, @default_max_tokens, true, @strict_tools)
        end

        def with_strict_tools : self
          self.class.new(@client, @model, @default_max_tokens, @prompt_caching, true)
        end

        def composes_native_output_with_tools? : Bool
          true
        end

        def rejects_forced_tool_choice? : Bool
          Anthropic.rejects_forced_tool_choice?(@model)
        end

        def completion_request(prompt : Crig::Completion::Message | String) : Crig::Completion::Request::CompletionRequestBuilder
          builder = Crig::Completion::Request::CompletionRequestBuilder.from_prompt(prompt).model(@model)
          if max_tokens = @default_max_tokens
            builder.max_tokens(max_tokens)
          else
            builder
          end
        end

        # A request the model cannot build is reported as the request failure
        # it is (`Crig::EncodeError` converts only into `ProviderError::Request`).
        private def build_payload(request : Crig::Completion::Request::CompletionRequest) : AnthropicCompletionRequest
          request = if request.max_tokens.nil?
                      if max_tokens = @default_max_tokens
                        Crig::Completion::Request::CompletionRequest.new(
                          request.chat_history,
                          model: request.model,
                          preamble: request.preamble,
                          documents: request.documents,
                          tools: request.tools,
                          temperature: request.temperature,
                          max_tokens: max_tokens,
                          tool_choice: request.tool_choice,
                          additional_params: request.additional_params,
                          output_schema: request.output_schema,
                        )
                      else
                        raise Crig::EncodeError.request("`max_tokens` must be set for Anthropic")
                      end
                    else
                      request
                    end

          AnthropicCompletionRequest.from_params(
            AnthropicRequestParams.new(@model, request, @prompt_caching, @strict_tools)
          )
        rescue error : Crig::EncodeError
          raise error.into_provider_error
        end

        def completion(request : Crig::Completion::Request::CompletionRequest)
          span = Crig::Span.chat_span("anthropic", @model, request.preamble, nil)

          payload = build_payload(request)
          response = @client.post_json("/v1/messages", payload.to_json_value.to_json)
          body = response.body
          if response.status_code >= 400
            raise Crig::ProviderError
              .from_http_response(response.status_code, body)
              .with_provider_request_id(response.headers["request-id"]?)
              .with_response_headers(response.headers)
          end

          parsed = JSON.parse(body)
          if parsed["error"]?
            raise Crig::ProviderError
              .from_http_response(response.status_code, body)
              .with_provider_request_id(response.headers["request-id"]?)
              .with_response_headers(response.headers)
          end

          provider_response = CompletionResponse.from_json_value(parsed)
          span.record_response_metadata(provider_response)
          if usage = provider_response.usage
            span.record_token_usage(usage)
          end
          provider_response.to_crig_response.with_transport_metadata(response.headers, body, parsed)
        end

        def into_agent_builder : Crig::AgentBuilder(self)
          Crig::AgentBuilder(self).new(self)
        end
      end

      struct AnthropicRequestParams
        getter model : String
        getter request : Crig::Completion::Request::CompletionRequest
        getter? prompt_caching : Bool
        getter? strict_tools : Bool

        # A TTL for the static prefix (tools and system), independent of the
        # conversation tail. `nil` inherits the top-level TTL.
        getter static_prefix_cache_ttl : CacheTtl?

        def initialize(@model : String, @request : Crig::Completion::Request::CompletionRequest, @prompt_caching : Bool = false, @strict_tools : Bool = false, @static_prefix_cache_ttl : CacheTtl? = nil)
        end
      end

      struct Client
        include Crig::CompletionClient(Crig::Providers::Anthropic::CompletionModel)

        def completion_model(model : String) : Crig::Providers::Anthropic::CompletionModel
          Crig::Providers::Anthropic::CompletionModel.new(self, model)
        end
      end

      # Telemetry trait implementation for Anthropic CompletionResponse
      struct CompletionResponse
        include Crig::Telemetry::ProviderResponseExt(Content, Usage)

        def response_id : String?
          @id
        end

        def response_model_name : String?
          @model
        end

        def output_messages : Array(Content)
          @content.to_a
        end

        def text_response : String?
          texts = @content.to_a.compact_map do |content|
            content.text if content.kind.text?
          end
          joined = texts.join
          joined.empty? ? nil : joined
        end

        def usage : Usage?
          @usage
        end
      end
    end
  end
end
