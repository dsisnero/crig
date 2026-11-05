require "http/client"
require "uri"
require "../../wire/wire"
require "../../wire/encoded"
require "../../wire/descriptor"
require "../../wire/mode"
require "../../operation/verify"
require "../../operation/verify_decoder"
require "./client"

module Crig
  module Providers
    module Anthropic
      module Wire
        # Anthropic's credential-check wire (upstream
        # `providers::anthropic::wire::Verify`, #2538, #2582): a `GET` of the
        # Messages API's model list with the provider's own headers —
        # `x-api-key`, `anthropic-version` and the betas — whose status is the
        # answer. The reply body is not interpreted, so a 2xx with no body still
        # verifies and a refusal is the credential's verdict.
        #
        # The key travels as a header, so `Encoded#inspect` (method and path
        # only) never states it (#2546).
        class Verify
          include Crig::Wire::Wire

          alias Op = Crig::Operation::Verify
          alias Frame = Crig::HttpClient::WireFrame
          alias Payload = Crig::Wire::Encoded

          # The provider this wire speaks to.
          getter client : Client

          def initialize(@client : Client)
          end

          def describe : Crig::Wire::Descriptor
            Crig::Wire::Descriptor.new("anthropic")
          end

          def encode(_request : Op::Request, _mode : Crig::Wire::Mode) : Payload
            target = URI.parse(@client.build_uri("/v1/models")).request_target
            http_request = HTTP::Request.new("GET", target)
            @client.messages_headers.each { |name, value| http_request.headers[name] = value }
            Crig::Wire::Encoded.new(
              http_request,
              Crig::HttpClient::Framing::Whole,
              route: "/v1/models",
            )
          end

          def decoder : Crig::Operation::VerifyDecoder
            Crig::Operation::VerifyDecoder.new
          end
        end
      end
    end
  end
end
