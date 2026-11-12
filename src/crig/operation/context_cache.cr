require "../wire/operation"
require "../wire/fold"
require "../wire/call"
require "../wire/reply"
require "../providers/gemini/cached_content"
require "../providers/gemini/cached_content/request"

module Crig
  module Operation
    # Creates, reads, lists, updates the expiry of, or deletes explicit context
    # caches (upstream `operation::ContextCache`, #2375). The request is one
    # `cachedContents` verb and a listing reads one page per call; the reply is
    # the one answer it carried.
    class ContextCache < Crig::Wire::Operation
      alias Request = Crig::Providers::Gemini::CachedContentRequest
      alias Event = Crig::Wire::Infallible
      alias End = Crig::Providers::Gemini::CachedContentReply
      alias Response = Crig::Providers::Gemini::CachedContentReply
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
