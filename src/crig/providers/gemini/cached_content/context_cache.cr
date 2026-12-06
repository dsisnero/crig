require "../../../wire/operation"
require "../../../wire/fold"
require "../../../wire/call"
require "../../../wire/reply"

module Crig
  module Providers
    module Gemini
      # Creates, reads, lists, updates the expiry of, or deletes explicit context
      # caches (upstream `providers/gemini/cached_content.rs::ContextCache`,
      # #2375). The request is one `cachedContents` verb and a listing reads one
      # page per call; the reply is the one answer it carried.
      #
      # The type lives with its provider, not in `operation`, because its
      # request and reply are Gemini's own (#2663: operation never depends on a
      # provider).
      class ContextCache < Crig::Wire::Operation
        alias Request = CachedContentRequest
        alias Event = Crig::Wire::Infallible
        alias End = CachedContentReply
        alias Response = CachedContentReply
        alias Fold = CachedContentFold

        def fold(_request : Request, _call : Crig::Wire::Call) : Fold
          Fold.new
        end
      end

      # The reply's one answer (upstream `operation::CachedContentFold`): a reply
      # with no body at all is an acknowledgement, since the status already
      # answered, and finishing never fails.
      class CachedContentFold
        include Crig::Wire::Fold

        # The operation has no events of its own to absorb.
        def absorb(_event : Crig::Wire::Infallible) : Nil
        end

        # The answer the reply carried, unchanged.
        def finish(
          end_value : ContextCache::End,
          _reply : Crig::Wire::Reply,
        ) : ContextCache::Response
          end_value
        end
      end
    end
  end
end
