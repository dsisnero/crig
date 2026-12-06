module Crig
  module Providers
    module Gemini
      # One `cachedContents` verb: what `Crig::Providers::Gemini::ContextCache` sends
      # (upstream `providers/gemini/cached_content.rs`'s `CachedContentRequest`).
      #
      # Crystal has no payload-carrying enum variants, so a request is a kind
      # plus the fields only that kind reads — the same shape
      # `CachedContentReply` uses for the answer.
      class CachedContentRequest
        enum Kind
          # `POST /v1beta/cachedContents`; answers with the resource.
          Create
          # `GET /v1beta/cachedContents/<id>`; answers with the resource.
          Get
          # `GET /v1beta/cachedContents?pageSize=…`, after `page_token` when
          # continuing; answers with one page.
          List
          # `PATCH /v1beta/cachedContents/<id>?updateMask=…`; answers with the
          # resource.
          UpdateExpiry
          # `DELETE /v1beta/cachedContents/<id>`; answers with `{}`.
          Delete
        end

        getter kind : Kind
        # The cache to create (`Create`).
        getter new_content : NewCachedContent?
        # The handle the verb targets (`Get`, `UpdateExpiry`, `Delete`).
        getter name : String?
        # The previous page's `nextPageToken`, nil for the first page (`List`).
        getter page_token : String?
        # The expiry to set (`UpdateExpiry`).
        getter expiry : CacheExpiry?

        private def initialize(
          @kind : Kind,
          @new_content : NewCachedContent? = nil,
          @name : String? = nil,
          @page_token : String? = nil,
          @expiry : CacheExpiry? = nil,
        )
        end

        # Create the cache `new_content` describes.
        def self.create(new_content : NewCachedContent) : self
          new(Kind::Create, new_content: new_content)
        end

        # Read the cache named `name`.
        def self.get(name : String) : self
          new(Kind::Get, name: name)
        end

        # Read one page of the collection, after `page_token` when continuing.
        def self.list(page_token : String? = nil) : self
          new(Kind::List, page_token: page_token)
        end

        # Push the expiry of the cache named `name` to `expiry`.
        def self.update_expiry(name : String, expiry : CacheExpiry) : self
          new(Kind::UpdateExpiry, name: name, expiry: expiry)
        end

        # Delete the cache named `name` before its expiry.
        def self.delete(name : String) : self
          new(Kind::Delete, name: name)
        end
      end
    end
  end
end
