require "http/client"
require "uri"
require "../../wire/wire"
require "../../wire/encoded"
require "../../wire/descriptor"
require "../../wire/mode"
require "../../operation/verify"
require "../../operation/verify_decoder"
require "./config"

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
        # It holds the configuration rather than a client (upstream's shape), so
        # a stored configuration rebuilds the check. The key travels as a
        # header, so `Encoded#inspect` (method and path only) never states it
        # (#2546).
        class Verify
          include Crig::Wire::Wire

          alias Op = Crig::Operation::Verify
          alias Frame = Crig::HttpClient::WireFrame

          include Crig::Wire::Document::Reassembling(Frame)

          # The document this wire's frames rebuild (upstream
          # `Wire::Reassembler`): none, unless the wire's operation has one to
          # rebuild (every completion wire names its own).
          def reassembler : Crig::Wire::Document::Reassemble(Frame)
            Crig::Wire::Document::Unreassembled(Frame).new
          end

          alias Payload = Crig::Wire::Encoded

          # The provider this wire speaks to.
          getter provider : AnthropicConfig

          def initialize(@provider : AnthropicConfig)
          end

          # A check for the client `client`, at the endpoint it resolved.
          def self.for_client(client : Client) : self
            new(client.config)
          end

          def describe : Crig::Wire::Descriptor
            Crig::Wire::Descriptor.new(@provider.dialect.name)
          end

          # The stored form (upstream's derive): the configuration, and nothing
          # else — the endpoint and headers are the dialect's.
          def to_json(json : JSON::Builder) : Nil
            json.object { json.field("provider") { @provider.to_json(json) } }
          end

          # The check a stored document describes.
          def self.from_json(string : String) : self
            new(AnthropicConfig.from_json_value(JSON.parse(string)["provider"]))
          end

          def encode(_request : Op::Request, _mode : Crig::Wire::Mode) : Payload
            target = URI.parse("#{@provider.base_url}/v1/models").request_target
            http_request = HTTP::Request.new("GET", target)
            @provider.headers.each { |name, value| http_request.headers[name] = value }
            Crig::Wire::Encoded.new(
              http_request,
              Crig::HttpClient::Framing::Whole,
              request_id_header: @provider.dialect.request_id_header,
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
