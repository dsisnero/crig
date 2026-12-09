require "http/headers"
require "http/request"
require "../observe"

module Crig
  module Observe
    # The request headers that carry a credential (upstream
    # `scrub::request_secrets`'s four names).
    CREDENTIAL_HEADERS = %w[authorization x-api-key api-key x-goog-api-key]

    # The secrets a request carries: each credential header's whole value and
    # the token after its scheme (`Bearer <token>`), plus the credentials in its
    # URI — origin-form request targets included, which have a query but no
    # absolute URL. The returned values are secrets: keep them runtime-only and
    # never write them into a diagnostic or an artifact.
    def self.request_secrets(request : HTTP::Request) : Array(String)
      secrets = [] of String

      CREDENTIAL_HEADERS.each do |name|
        request.headers.get?(name).try do |values|
          values.each do |value|
            secrets << value
            if space = value.index(' ')
              secrets << value[space + 1..]
            end
          end
        end
      end

      secrets.concat(diagnostic_url_secrets(request.resource))
      secrets.reject!(&.empty?)
      secrets
    end
  end
end
