require "http/client"
require "uri"
require "../../../wire/wire"
require "../../../wire/encoded"
require "../../../wire/descriptor"
require "../../../wire/mode"
require "../../../encode_error"
require "../../../operation/verify"
require "../../../operation/verify_decoder"
require "../config"

module Crig
  module Providers
    module OpenAI
      module Wire
        # The credential-check wire (upstream `providers::openai::wire::Verify`,
        # #2538): a `GET` of the dialect's verification path whose status is
        # the answer. A dialect that checks credentials by another means (a
        # token exchange, for instance) states no path, and the request is
        # refused rather than costing tokens.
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

          # Which provider, and how to reach it.
          getter provider : OpenAIConfig

          def initialize(@provider : OpenAIConfig)
          end

          def describe : Crig::Wire::Descriptor
            Crig::Wire::Descriptor.new(@provider.dialect.name)
          end

          # The stored form (upstream's derive): the configuration, and nothing
          # else. A calling client's identity headers are not part of it — a
          # session token is a credential, and upstream's struct has no such
          # field.
          def to_json(json : JSON::Builder) : Nil
            json.object { json.field("provider") { @provider.to_json(json) } }
          end

          # The check a stored document describes.
          def self.from_json(string : String) : self
            new(OpenAIConfig.from_json_value(JSON.parse(string)["provider"]))
          end

          def encode(_request : Op::Request, _mode : Crig::Wire::Mode) : Payload
            path = @provider.dialect.quirks.verify_path
            if path.empty?
              raise Crig::EncodeError.request(
                "#{@provider.dialect.name} offers no endpoint that checks a credential without consuming tokens"
              )
            end

            target = URI.parse(@provider.uri(path)).request_target
            http_request = HTTP::Request.new("GET", target)
            @provider.authenticate.each { |name, value| http_request.headers[name] = value }
            @provider.apply_modality_envelope(http_request)
            Crig::Wire::Encoded.new(
              http_request,
              Crig::HttpClient::Framing::Whole,
              request_id_header: @provider.dialect.request_id_header,
              route: path,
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
