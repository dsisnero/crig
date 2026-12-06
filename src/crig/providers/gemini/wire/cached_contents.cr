require "http/client"
require "uri"
require "../../../wire/wire"
require "../../../wire/encoded"
require "../../../wire/descriptor"
require "../../../wire/mode"
require "../../../encode_error"
require "../cached_content/context_cache"
require "../config"
require "../cached_content"
require "../cached_content/request"
require "./cached_contents_decoder"

module Crig
  module Providers
    module Gemini
      module Wire
        # Gemini's `cachedContents` wire (upstream
        # `providers/gemini/cached_content.rs`'s `CachedContents`, #2375): the
        # explicit context-cache resource, one verb per request, whole-JSON in
        # both directions. Both modes send the one request — a resource call
        # never streams.
        #
        # A handle is validated before anything is built, so an id carrying a
        # `?`, `#` or `/` fails as a request rather than retargeting the call,
        # and an empty cache is refused before it bills.
        class CachedContents
          include Crig::Wire::Wire

          alias Op = Crig::Providers::Gemini::ContextCache
          alias Frame = Crig::HttpClient::WireFrame

          include Crig::Wire::Document::Reassembling(Frame)

          # The document this wire's frames rebuild (upstream
          # `Wire::Reassembler`): none, unless the wire's operation has one to
          # rebuild (every completion wire names its own).
          def reassembler : Crig::Wire::Document::Reassemble(Frame)
            Crig::Wire::Document::Unreassembled(Frame).new
          end

          alias Payload = Crig::Wire::Encoded

          # The credential and API root every route is built from.
          getter provider : GeminiConfig
          # Entries requested per listing page; Gemini caps one page at 1,000.
          getter page_size : Int32

          def initialize(@provider : GeminiConfig, @page_size : Int32 = MAX_CACHE_PAGE_SIZE)
          end

          # List `page_size` entries per request.
          def with_page_size(page_size : Int32) : self
            self.class.new(@provider, page_size)
          end

          # The provider this wire speaks to. No model: a cache is addressed by
          # its own handle, not by the model that reads it.
          def describe : Crig::Wire::Descriptor
            Crig::Wire::Descriptor.new(Crig::Providers::Gemini::PROVIDER_NAME)
          end

          def encode(request : Op::Request, _mode : Crig::Wire::Mode) : Payload
            case request.kind
            in .create?
              new_content = request.new_content ||
                            raise Crig::EncodeError.request("a create carries the cache to create")
              # An empty cache bills for storage and caches nothing.
              new_content.validate
              encoded("POST", CACHED_CONTENTS_PATH, new_content.to_json_value.to_json.to_slice)
            in .get?
              encoded("GET", resource_path(handle_of(request)))
            in .list?
              encoded("GET", list_path(request.page_token))
            in .update_expiry?
              name = handle_of(request)
              expiry = request.expiry ||
                       raise Crig::EncodeError.request("an expiry update carries the expiry to set")
              patch, mask = expiry_patch(expiry)
              encoded("PATCH", "#{resource_path(name)}?updateMask=#{mask}", patch)
            in .delete?
              encoded("DELETE", resource_path(handle_of(request)))
            end
          end

          def decoder : CachedContentsDecoder
            CachedContentsDecoder.new
          end

          # The stored form (upstream's derive): the configuration and the
          # listing page size.
          def to_json(json : JSON::Builder) : Nil
            json.object do
              json.field("provider") { @provider.to_json(json) }
              json.field("page_size", @page_size)
            end
          end

          # The wire a stored document describes.
          def self.from_json(string : String) : self
            value = JSON.parse(string)
            new(
              GeminiConfig.from_json(value["provider"].to_json),
              value["page_size"].as_i.to_i32,
            )
          end

          # The handle a verb targets. A verb that names none is a request the
          # caller built wrong, not one the provider can answer.
          private def handle_of(request : Op::Request) : String
            request.name || raise Crig::EncodeError.request("a resource verb carries the cache handle")
          end

          # One request over `path`, with the credential on the query and the
          # body's bytes when it has any.
          private def encoded(method : String, path : String, body : Bytes? = nil) : Payload
            target = URI.parse(@provider.uri(path)).request_target
            Crig::Wire::Encoded.new(
              HTTP::Request.new(method, target),
              Crig::HttpClient::Framing::Whole,
              body: Crig::Wire::Body.new(body || Bytes.empty),
            )
          end

          # A listing request, after `page_token` when continuing. The cursor is
          # caller data: percent-encoding keeps it from injecting a query.
          private def list_path(page_token : String?) : String
            params = URI::Params.new
            params["pageSize"] = @page_size.to_s
            params["pageToken"] = page_token if page_token
            "#{CACHED_CONTENTS_PATH}?#{params}"
          end

          # The expiry patch, with the update mask naming its only field.
          private def expiry_patch(expiry : CacheExpiry) : Tuple(Bytes, String)
            field = expiry.kind.ttl? ? "ttl" : "expireTime"
            patch = {field => expiry.value}.to_json
            {patch.to_slice, field}
          end

          private def resource_path(name : String) : String
            Gemini.cached_content_resource_path(name)
          end
        end
      end
    end
  end
end
