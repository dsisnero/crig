require "./document_range"

module Crig::Completion
  # Tagged source locations follow the pinned stored-history representation.
  struct SourceLocation
    enum Kind
      Document
      Url
      File
      SearchResult
      ToolOutput
    end

    getter kind : Kind
    getter index : UInt32?
    getter id : String?
    getter within : DocumentRange?
    getter url : String?
    getter file_id : String?
    getter filename : String?
    getter container_id : String?
    getter source : String?
    getter blocks : Range(UInt32, UInt32)?

    private def initialize(@kind : Kind, @index : UInt32? = nil, @id : String? = nil, @within : DocumentRange? = nil, @url : String? = nil, @file_id : String? = nil, @filename : String? = nil, @container_id : String? = nil, @source : String? = nil, @blocks : Range(UInt32, UInt32)? = nil)
    end

    def self.document(index : UInt32? = nil, id : String? = nil, within : DocumentRange? = nil) : self
      new(Kind::Document, index: index, id: id, within: within)
    end

    def self.url(url : String) : self
      new(Kind::Url, url: url)
    end

    def self.file(file_id : String, filename : String? = nil, container_id : String? = nil) : self
      new(Kind::File, file_id: file_id, filename: filename, container_id: container_id)
    end

    def self.search_result(index : UInt32, source : String, blocks : Range(UInt32, UInt32)? = nil) : self
      new(Kind::SearchResult, index: index, source: source, blocks: blocks)
    end

    def self.tool_output(id : String) : self
      new(Kind::ToolOutput, id: id)
    end

    def to_json(json : JSON::Builder) : Nil
      json.object do
        case @kind
        in .document?
          json.field "type", "document"
          json.field "index", @index if @index
          json.field "id", @id if @id
          json.field "within", @within if @within
        in .url?
          json.field "type", "url"
          json.field "url", @url
        in .file?
          json.field "type", "file"
          json.field "file_id", @file_id
          json.field "filename", @filename if @filename
          json.field "container_id", @container_id if @container_id
        in .search_result?
          json.field "type", "search_result"
          json.field "index", @index
          json.field "source", @source
          if blocks = @blocks
            json.field "blocks" do
              json.object do
                json.field "start", blocks.begin
                json.field "end", blocks.end
              end
            end
          end
        in .tool_output?
          json.field "type", "tool_output"
          json.field "id", @id
        end
      end
    end

    private def self.optional(fields : Hash(String, String), key : String, type : T.class) : T? forall T
      raw = fields[key]?
      return unless raw && raw != "null"
      T.from_json(raw)
    end

    private def self.required(fields : Hash(String, String), key : String, type : T.class) : T forall T
      optional(fields, key, type) || raise JSON::ParseException.new("missing source #{key}", 0, 0)
    end

    def self.new(pull : JSON::PullParser) : self
      # Capture tokens before dispatch so unrelated variant fields are ignored,
      # and UInt64 document offsets never pass through JSON::Any's Int64 slot.
      fields = {} of String => String
      pull.read_object { |key| fields[key] = pull.read_raw }
      case required(fields, "type", String)
      when "document"
        document(optional(fields, "index", UInt32), optional(fields, "id", String), optional(fields, "within", DocumentRange))
      when "url" then url(required(fields, "url", String))
      when "file"
        file(required(fields, "file_id", String), optional(fields, "filename", String), optional(fields, "container_id", String))
      when "search_result"
        bounds = optional(fields, "blocks", Hash(String, UInt32))
        blocks = bounds.try { |range| range["start"]...range["end"] }
        search_result(required(fields, "index", UInt32), required(fields, "source", String), blocks)
      when "tool_output" then tool_output(required(fields, "id", String))
      else                    raise JSON::ParseException.new("unknown source location", 0, 0)
      end
    end
  end
end
