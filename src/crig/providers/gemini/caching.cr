require "digest/sha256"
require "json"

module Crig
  module Providers
    module Gemini
      # Gemini's automatic explicit caching (upstream
      # `providers/gemini/caching.rs`). The request math lives here: everything
      # a cache decision reads from a `generateContent` body's **bytes**, with
      # no transport, clock or shared book involved.
      module Caching
        # The top-level fields a cache holds. A request that reads a cache sends
        # neither them nor the contents the cache covers.
        PREFIX_KEYS = ["systemInstruction", "tools", "toolConfig"]

        # How much of a digest ends a cache's display name, which is how a
        # resumed run recognizes a cache Google still has (`CacheBook#prove`).
        SHORT_DIGEST_LENGTH = 40
      end
    end
  end
end

require "./caching/raw_json"
require "./caching/lease"
require "./caching/auto_cache"
require "./caching/created_cache"
require "./caching/cache_event"
require "./caching/cache_report"
require "./caching/parsed"
require "./caching/request_body"
require "./caching/plan"
require "./caching/cache_book"
require "./caching/cache_book_io"
require "./caching/caching_transport"
require "./caching/model_caching"
