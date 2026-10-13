module Crig
  module Providers
    module Gemini
      CACHED_CONTENTS_PATH = "/v1beta/cachedContents"

      # Qualifies a bare model id to `models/<id>`, idempotently (upstream
      # #2375).
      def self.qualify_model(model : String) : String
        model.starts_with?("models/") ? model : "models/#{model}"
      end

      # Builds `/v1beta/cachedContents/<id>` from a bare id or prefixed handle.
      # Rejects an empty id and any character other than ASCII letters, digits,
      # `-`, and `_` to prevent path traversal, query injection, or retargeting
      # — this is the path that deletes (upstream #2375).
      def self.cached_content_resource_path(name : String) : String
        id = name.starts_with?("cachedContents/") ? name["cachedContents/".size..] : name
        valid = !id.empty? && id.each_char.all? { |char| char.ascii_alphanumeric? || char == '-' || char == '_' }
        unless valid
          raise Crig::Completion::CompletionError.new(
            "`#{name}` is not a cached content handle; expected `cachedContents/<id>` or a bare " \
            "`<id>` of letters, digits, `-` and `_`. The id is spliced into the request path, " \
            "where a `?`, `#` or `/` silently retargets the call at a different resource — " \
            "and this is the path that deletes",
            Crig::Completion::CompletionError::Kind::RequestError)
        end
        "#{CACHED_CONTENTS_PATH}/#{id}"
      end

      # A relative lifetime or absolute expiry time for cached content.
      struct CacheExpiry
        enum Kind
          Ttl
          ExpireTime
        end

        getter kind : Kind
        getter value : String

        def initialize(@kind : Kind, @value : String)
        end

        def self.ttl(ttl : Time::Span) : self
          new(Kind::Ttl, ttl_string(ttl))
        end

        def self.expire_time(timestamp : String) : self
          new(Kind::ExpireTime, timestamp)
        end

        # Gemini's duration encoding: fractional seconds with an `s` suffix.
        def self.ttl_string(ttl : Time::Span) : String
          total = ttl.total_seconds
          whole = total.to_i64
          nanos = ((total - whole) * 1_000_000_000).round.to_i64
          "#{whole}.#{nanos.to_s.rjust(9, '0')}s"
        end
      end

      # Content and configuration for creating a cache. Supply content or a
      # system instruction before creation. The expiry builder keeps relative
      # and absolute expiry mutually exclusive (upstream #2375).
      class NewCachedContent
        getter model : String
        getter contents : Array(JSON::Any)
        getter system_instruction : JSON::Any?
        getter tools : Array(JSON::Any)?
        getter tool_config : JSON::Any?
        getter display_name : String?
        getter ttl : String?
        getter expire_time : String?

        def initialize(model : String)
          @model = Gemini.qualify_model(model)
          @contents = [] of JSON::Any
        end

        # Append a user-role text content block.
        def content(text : String) : self
          @contents << JSON.parse(%({"role":"user","parts":[{"text":#{text.to_json}}]}))
          self
        end

        # Append an already-built content block (multimodal payloads).
        def content_block(content : JSON::Any) : self
          @contents << content
          self
        end

        def system_instruction(text : String) : self
          @system_instruction = JSON.parse(%({"role":"model","parts":[{"text":#{text.to_json}}]}))
          self
        end

        # Set the tools inherited by requests using this cache.
        def tools(tools : Array(Tool)) : self
          @tools = tools.map { |tool| JSON.parse(tool.to_json) }
          self
        end

        # Set the tool configuration inherited by requests using this cache.
        def tool_config(tool_config : ToolConfig) : self
          @tool_config = JSON.parse(tool_config.to_json)
          self
        end

        def display_name(name : String) : self
          @display_name = name
          self
        end

        # Set the expiry. Setting it twice replaces the previous value rather
        # than sending both, which the API rejects.
        def expiry(expiry : CacheExpiry) : self
          case expiry.kind
          in .ttl?
            @ttl = expiry.value
            @expire_time = nil
          in .expire_time?
            @expire_time = expiry.value
            @ttl = nil
          end
          self
        end

        def validate : Nil
          if @contents.empty? && @system_instruction.nil?
            raise Crig::Completion::CompletionError.new(
              "a cached content needs contents or a system instruction; an empty cache would " \
              "bill for storage and cache nothing",
              Crig::Completion::CompletionError::Kind::RequestError)
          end
        end

        def to_json_value : JSON::Any
          fields = {} of String => JSON::Any
          fields["model"] = JSON::Any.new(@model)
          fields["contents"] = JSON::Any.new(@contents) unless @contents.empty?
          if system_instruction = @system_instruction
            fields["systemInstruction"] = system_instruction
          end
          if tools = @tools
            fields["tools"] = JSON::Any.new(tools)
          end
          if tool_config = @tool_config
            fields["toolConfig"] = tool_config
          end
          if display_name = @display_name
            fields["displayName"] = JSON::Any.new(display_name)
          end
          if ttl = @ttl
            fields["ttl"] = JSON::Any.new(ttl)
          end
          if expire_time = @expire_time
            fields["expireTime"] = JSON::Any.new(expire_time)
          end
          JSON.parse(fields.to_json)
        end
      end

      # Storage accounting Gemini reports for a cached content.
      struct CachedContentUsage
        include JSON::Serializable

        @[JSON::Field(key: "totalTokenCount")]
        getter total_token_count : Int64 = 0
      end

      # A cached content resource as Gemini reports it.
      struct CachedContent
        include JSON::Serializable

        getter name : String
        getter model : String = ""
        @[JSON::Field(key: "displayName")]
        getter display_name : String?
        @[JSON::Field(key: "createTime")]
        getter create_time : String?
        @[JSON::Field(key: "updateTime")]
        getter update_time : String?
        @[JSON::Field(key: "expireTime")]
        getter expire_time : String?
        @[JSON::Field(key: "usageMetadata")]
        getter usage_metadata : CachedContentUsage?
      end
    end
  end
end
