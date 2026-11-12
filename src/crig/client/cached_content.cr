require "json"
require "../driver/model"
require "../providers/gemini/cached_content"
require "../providers/gemini/cached_content/request"

module Crig
  module Driver
    # The explicit context-cache verbs of a model over Gemini's `cachedContents`
    # wire (upstream `client/cached_content.rs`, #2375). Each is one call
    # through the driver, and a request that targets an existing handle maps
    # HTTP 403 and 404 to a cache that is gone
    # (`ProviderError::CacheExpired`), keeping the reply and the handle.
    #
    # Upstream defines these as `create`/`get`/`list`/`update_expiry`/`delete`
    # on `Model<CachedContents, T>`. The port cannot: `Driver::Model` is one
    # class for every wire, its `list` already reads a listing operation's
    # pages, and a method body has to type-check for every wire it is reachable
    # from. The verbs are therefore named for what they act on. A verb called on
    # a model over any other wire does not compile, as upstream's bound
    # requires.
    class Model(W, T)
      # Create the cache `new_content` describes, returning its handle and
      # storage usage.
      def create_cached_content(
        new_content : Crig::Providers::Gemini::NewCachedContent,
      ) : Crig::Providers::Gemini::CachedContent
        call(Crig::Providers::Gemini::CachedContentRequest.create(new_content)).resource
      end

      # Read one cached content by handle.
      def get_cached_content(name : String) : Crig::Providers::Gemini::CachedContent
        call(Crig::Providers::Gemini::CachedContentRequest.get(name)).resource
      rescue error : Crig::ProviderError
        raise Crig::Providers::Gemini.on_handle(error, name)
      end

      # Every cache this credential can see, one page per call.
      def list_cached_contents : Array(Crig::Providers::Gemini::CachedContent)
        model = self
        pages = Crig::Driver.follow_cursors(name, "cached_content") do |cursor|
          reply = model.call(Crig::Providers::Gemini::CachedContentRequest.list(cursor))
          {reply.entries, reply.next_page_token}
        end
        pages.flatten
      end

      # Push the expiry of the cache named `name` to `expiry`, without touching
      # its immutable content.
      def update_cached_content_expiry(
        name : String,
        expiry : Crig::Providers::Gemini::CacheExpiry,
      ) : Crig::Providers::Gemini::CachedContent
        call(Crig::Providers::Gemini::CachedContentRequest.update_expiry(name, expiry)).resource
      rescue error : Crig::ProviderError
        raise Crig::Providers::Gemini.on_handle(error, name)
      end

      # Delete the cache named `name` before its expiry. A cache that is already
      # gone answers 403/404 and is reported as `CacheExpired`.
      def delete_cached_content(name : String) : Nil
        call(Crig::Providers::Gemini::CachedContentRequest.delete(name))
        nil
      rescue error : Crig::ProviderError
        raise Crig::Providers::Gemini.on_handle(error, name)
      end
    end
  end
end
