require "../http_client"

module Crig
  module Observe
    # Where a provider attempt failed (upstream
    # `observe::adapter::AdapterErrorBoundary`, #2502/#2582). A report's kind
    # classifies what went wrong; the boundary says which layer read it, so an
    # observation adapter files an attempt by where it failed rather than by
    # parsing the message.
    enum AdapterErrorBoundary
      # Request construction or validation failed.
      Request
      # The provider returned a failure response or an error envelope.
      ProviderResponse
      # Response decoding or validation failed.
      Decode
      # A typed transport termination was reported.
      Transport
      # An erased client error does not establish a more specific boundary.
      Unknown

      # The boundary a typed transport failure identifies (upstream
      # `AdapterErrorBoundary::from_http`): a malformed request is its
      # construction, a wrong content type is the decode, an early end is the
      # transport, a rejected status is the provider's reply, and an erased
      # client error is unknown.
      def self.from_http(error : Crig::HttpClient::Error) : self
        case error.kind
        in .protocol?, .invalid_header_value?, .no_headers?
          Request
        in .invalid_content_type?
          Decode
        in .stream_ended?
          Transport
        in .invalid_status_code?, .invalid_status_code_with_message?
          ProviderResponse
        in .instance?
          Unknown
        end
      end

      # The boundary's stable snake-case wire code, as the adapter records it.
      def as_str : String
        to_s.underscore
      end
    end
  end
end
