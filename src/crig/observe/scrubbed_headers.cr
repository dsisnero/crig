require "http/headers"
require "../observe"

module Crig
  module Observe
    # The response headers an observation keeps, by name (upstream
    # `scrub::headers`). The list is fixed, which bounds both cardinality and
    # exposure: an arbitrary `x-*` header, a cookie, an authentication header or
    # the changing `Date` is never persisted.
    SCRUBBED_HEADERS = %w[
      retry-after
      request-id
      x-request-id
      x-goog-request-id
      x-ratelimit-limit-requests
      x-ratelimit-remaining-requests
      x-ratelimit-reset-requests
      x-ratelimit-limit-tokens
      x-ratelimit-remaining-tokens
      x-ratelimit-reset-tokens
    ]

    # The allowlisted headers `headers` carries, each value scrubbed with the
    # attempt's secrets: a credential echoed back is `"[redacted]"`, and an
    # oversized value is `"[truncated]"`. A name the reply did not carry is
    # absent; no allowlisted names at all is an empty map, not nil.
    def self.scrubbed_headers(headers : HTTP::Headers, secrets : Array(String)) : Hash(String, String)
      SCRUBBED_HEADERS.each_with_object({} of String => String) do |name, kept|
        value = headers[name]?
        kept[name] = scrub_diagnostic(value, secrets) if value
      end
    end
  end
end
