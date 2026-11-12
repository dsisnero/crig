require "log"

require "./cached_content/request"

module Crig
  module Providers
    module Gemini
      CACHED_CONTENTS_PATH = "/v1beta/cachedContents"

      # Gemini caps a page of `cachedContents` at 1000.
      MAX_CACHE_PAGE_SIZE = 1000

      # The listing cursor guard: a cursor that keeps changing without making
      # progress stops here, matching the driver's shared page ceiling
      # (upstream #2379).
      MAX_LISTING_PAGES = Crig::Providers::Internal::ModelListing::MAX_LISTING_PAGES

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
          raise Crig::EncodeError.request(
            "`#{name}` is not a cached content handle; expected `cachedContents/<id>` or a bare " \
            "`<id>` of letters, digits, `-` and `_`. The id is spliced into the request path, " \
            "where a `?`, `#` or `/` silently retargets the call at a different resource — " \
            "and this is the path that deletes")
        end
        "#{CACHED_CONTENTS_PATH}/#{id}"
      end

      # Converts a 403 or 404 reply for the existing handle `name` to a
      # `CacheExpired` failure, keeping the reply. Other failures are
      # unchanged. Call only for existing handles, never for cache creation
      # (upstream #2379).
      def self.on_handle(error : Crig::ProviderError, name : String) : Crig::ProviderError
        status = error.provider_response_status
        return error unless status == 403 || status == 404

        response = error.provider_response || Crig::ProviderResponseError.new
        Crig::ProviderError.cache_expired(name, response)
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

        # Append a user-role text content block. The part serializes the way
        # upstream's `Part` does, `thought` included: the recorded
        # `cachedContents` requests Google accepted carry it.
        def content(text : String) : self
          @contents << text_part(text, "user")
          self
        end

        # Append an already-built content block (multimodal payloads).
        def content_block(content : JSON::Any) : self
          @contents << content
          self
        end

        def system_instruction(text : String) : self
          @system_instruction = text_part(text, "model")
          self
        end

        # One text part, as upstream's `Part::from(text)` serializes it.
        private def text_part(text : String, role : String) : JSON::Any
          JSON.parse(%({"parts":[{"text":#{text.to_json},"thought":false}],"role":#{role.to_json}}))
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
            raise Crig::EncodeError.request(
              "a cached content needs contents or a system instruction; an empty cache would " \
              "bill for storage and cache nothing")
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

      # One page of a `cachedContents` listing (upstream #2375). `cachedContents`
      # is required so the shape is distinguished from a resource during
      # decoding; a folded reply's `nextPageToken` is always absent.
      struct CachedContentPage
        include JSON::Serializable

        @[JSON::Field(key: "cachedContents")]
        getter cached_contents : Array(CachedContent)
        @[JSON::Field(key: "nextPageToken")]
        getter next_page_token : String? = nil

        def initialize(@cached_contents : Array(CachedContent), @next_page_token : String? = nil)
        end
      end

      # A resource, listing page, or empty acknowledgement from
      # `cachedContents`. Malformed bodies fail decoding rather than
      # representing absent resources (upstream #2375).
      class CachedContentReply
        enum Kind
          Resource
          Page
          Acknowledged
        end

        getter kind : Kind
        getter resource_value : CachedContent?
        getter page : CachedContentPage?

        private def initialize(
          @kind : Kind,
          @resource_value : CachedContent? = nil,
          @page : CachedContentPage? = nil,
        )
        end

        def self.resource(content : CachedContent) : self
          new(Kind::Resource, resource_value: content)
        end

        def self.page_value(page : CachedContentPage) : self
          new(Kind::Page, page: page)
        end

        def self.acknowledged : self
          new(Kind::Acknowledged)
        end

        # Extract the resource returned by creation, lookup, or expiry update.
        def resource : CachedContent
          content = @resource_value
          return content if @kind.resource? && content

          raise Crig::ProviderError.response(
            "the reply carried #{carried}, not one cached content")
        end

        # The cursor of the page after this one. An empty cursor counts as
        # absent: re-sending an empty `pageToken` returns the same page forever.
        def next_page_token : String?
          page = @page
          return unless page

          token = page.next_page_token
          token.nil? || token.empty? ? nil : token
        end

        # The entries of one listing page. An empty collection is answered with
        # the empty object, which is `Acknowledged`.
        def entries : Array(CachedContent)
          case @kind
          in .page?         then @page.try(&.cached_contents) || [] of CachedContent
          in .acknowledged? then [] of CachedContent
          in .resource?
            raise Crig::ProviderError.response(
              "the reply carried #{carried}, not a listing page")
          end
        end

        private def carried : String
          case @kind
          in .resource?     then "one cached content"
          in .page?         then "a listing page"
          in .acknowledged? then "nothing to read, only a success status"
          end
        end
      end

      # Classify a page, empty acknowledgement, or resource. Malformed bodies
      # remain decoding failures (upstream #2375).
      def self.classify_cached_content_reply(body : String?) : CachedContentReply
        return CachedContentReply.acknowledged if body.nil? || body.empty?

        if page = try_cached_content_page(body)
          return CachedContentReply.page_value(page)
        end
        if cached_content_acknowledgement?(body)
          return CachedContentReply.acknowledged
        end
        if content = try_cached_content(body)
          return CachedContentReply.resource(content)
        end

        begin
          JSON.parse(body)
        rescue error : JSON::ParseException
          raise Crig::ProviderError.json(error)
        end
        raise Crig::ProviderError.json(
          Exception.new("the reply is neither a cached content, a listing page, nor an acknowledgement"))
      end

      private def self.try_cached_content_page(body : String) : CachedContentPage?
        CachedContentPage.from_json(body)
      rescue JSON::ParseException | JSON::SerializableError
        nil
      end

      private def self.try_cached_content(body : String) : CachedContent?
        CachedContent.from_json(body)
      rescue JSON::ParseException | JSON::SerializableError
        nil
      end

      private def self.cached_content_acknowledgement?(body : String) : Bool
        JSON.parse(body).as_h?.try(&.empty?) == true
      rescue JSON::ParseException
        false
      end

      # The `cachedContents` resource client: the create/get/list/update/delete
      # lifecycle over a Gemini client (upstream #2375).
      class CachedContentClient
        getter client : Client
        getter page_size : Int32

        def initialize(@client : Client, @page_size : Int32 = MAX_CACHE_PAGE_SIZE)
        end

        def with_page_size(page_size : Int32) : self
          self.class.new(@client, page_size)
        end

        def create(new : NewCachedContent) : CachedContent
          validate_cache(new)
          response = @client.post_json(CACHED_CONTENTS_PATH, new.to_json_value.to_json)
          decode(response).resource
        end

        def get(name : String) : CachedContent
          path = resource_path(name)
          decode(@client.get(path), name).resource
        end

        # List every cached content, following the pages until the cursor is
        # absent or empty, a repeated cursor would re-send the same request, or
        # the page ceiling is reached. Each guard other than normal exhaustion
        # warns, since the caller only sees the pages fetched so far
        # (upstream #2379).
        def list : Array(CachedContent)
          entries = [] of CachedContent
          token : String? = nil
          pages = 0
          hit_ceiling = false
          loop do
            reply = decode(@client.get(list_path(token)))
            entries.concat(reply.entries)
            pages += 1
            next_token = reply.next_page_token
            break if next_token.nil?
            if next_token == token
              Log.warn { "cached content listing repeated its pagination cursor; returning the pages fetched so far" }
              break
            end
            if pages >= MAX_LISTING_PAGES
              hit_ceiling = true
              break
            end
            token = next_token
          end
          if hit_ceiling
            Log.warn { "cached content listing hit its #{MAX_LISTING_PAGES}-page ceiling with a cursor still advancing; returning the pages fetched so far" }
          end
          entries
        end

        def update_expiry(name : String, expiry : CacheExpiry) : CachedContent
          path = resource_path(name)
          field, value = expiry_field_and_value(expiry)
          body = {field => value}.to_json
          decode(@client.patch_json("#{path}?updateMask=#{field}", body), name).resource
        end

        def delete(name : String) : Nil
          path = resource_path(name)
          decode(@client.delete(path), name).entries
          nil
        end

        # A request the client cannot build is reported as the request failure
        # it is (`Crig::EncodeError` converts only into `ProviderError::Request`).
        private def resource_path(name : String) : String
          Gemini.cached_content_resource_path(name)
        rescue error : Crig::EncodeError
          raise error.into_provider_error
        end

        private def validate_cache(new : NewCachedContent) : Nil
          new.validate
        rescue error : Crig::EncodeError
          raise error.into_provider_error
        end

        private def list_path(token : String?) : String
          params = URI::Params.new
          params["pageSize"] = @page_size.to_s
          params["pageToken"] = token if token
          "#{CACHED_CONTENTS_PATH}?#{params}"
        end

        private def expiry_field_and_value(expiry : CacheExpiry) : Tuple(String, String)
          if expiry.kind.ttl?
            {"ttl", expiry.value}
          else
            {"expireTime", expiry.value}
          end
        end

        # A non-2xx reply is triaged by status, never deserialized. When
        # `name` is present its 403/404 becomes a `CacheExpired` failure;
        # every other status keeps its provider response (upstream #2379).
        private def decode(response : HTTP::Client::Response, name : String? = nil) : CachedContentReply
          if response.status_code >= 400
            error = Crig::ProviderError.from_http_response(response.status_code, response.body)
              .with_response_headers(response.headers)
            error = Gemini.on_handle(error, name) if name
            raise error
          end
          Gemini.classify_cached_content_reply(response.body)
        end
      end

      struct Client
        # Gemini's explicit context cache on its own wire (upstream
        # `client/gemini.rs`'s `cached_contents`): create, read, list, update the
        # expiry of, and delete `cachedContents` through the driver.
        def cached_contents(
          page_size : Int32 = MAX_CACHE_PAGE_SIZE,
        ) : Crig::Driver::Model(Wire::CachedContents, Crig::Driver::HttpTransport(Crig::HttpClient::Native))
          Crig::Driver::Model.new(
            Wire::CachedContents.new(config, page_size),
            Crig::Driver::HttpTransport.new(
              Crig::HttpClient::Native.new(Crig::HttpClient.origin(@base_url)),
            ),
          )
        end

        # The port's own `cachedContents` client, which predates the wire: it
        # owns its transport instead of driving one. Retiring it in favour of
        # the model's verbs is registered in `plans/v43.md` Phase 8.
        def cached_content_client(page_size : Int32 = MAX_CACHE_PAGE_SIZE) : CachedContentClient
          CachedContentClient.new(self, page_size)
        end
      end
    end
  end
end
