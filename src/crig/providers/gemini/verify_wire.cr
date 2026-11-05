require "http/client"
require "uri"
require "../../wire/wire"
require "../../wire/encoded"
require "../../wire/descriptor"
require "../../wire/mode"
require "../../operation/verify"
require "./client"
require "./verify_decoder"

module Crig
  module Providers
    module Gemini
      module Wire
        # Gemini's credential-check wire (upstream
        # `providers::gemini::model_listing::VerifyKey`, #2538, #2582): a `GET`
        # of the model list whose credential travels as the `?key=` query the
        # provider's other routes use, so the request authenticates exactly as
        # they do and the reply's status is the answer.
        #
        # The query is part of the request and stays on it; the rendering drops
        # it, so a log of the check never states the key (#2546).
        class VerifyKey
          include Crig::Wire::Wire

          alias Op = Crig::Operation::Verify
          alias Frame = Crig::HttpClient::WireFrame
          alias Payload = Crig::Wire::Encoded

          # The provider this wire speaks to.
          getter client : Client

          def initialize(@client : Client)
          end

          def describe : Crig::Wire::Descriptor
            Crig::Wire::Descriptor.new(Crig::Providers::Gemini::PROVIDER_NAME)
          end

          def encode(_request : Op::Request, _mode : Crig::Wire::Mode) : Payload
            target = URI.parse(@client.build_uri("/v1beta/models")).request_target
            Crig::Wire::Encoded.new(
              HTTP::Request.new("GET", target),
              Crig::HttpClient::Framing::Whole,
              route: "/v1beta/models",
            )
          end

          def decoder : Crig::Providers::Gemini::VerifyKeyDecoder
            Crig::Providers::Gemini::VerifyKeyDecoder.new
          end
        end
      end
    end
  end
end
