require "http/client"
require "json"
require "uri"
require "../../wire/secret"
require "../../wire/wire"
require "../../wire/encoded"
require "../../wire/descriptor"
require "../../wire/mode"
require "../../wire/json_decoder"
require "./evaluation"
require "./request"

module Crig
  module Providers
    module Typesafeai
      # The Typesafe API's endpoint for the evaluation model.
      JEV_ENDPOINT = "https://api.typesafe.ai/v1/systemone"
      # The model the configuration addresses by default.
      JEV_DEFAULT_MODEL = "jev-latest"
      # The reply header carrying the transport request id.
      JEV_REQUEST_ID_HEADER = "x-typesafe-request-id"
      # The provider descriptor name, as records and telemetry spell it.
      PROVIDER_NAME = "typesafeai"

      # The settings of a Jev evaluation (upstream `JevConfig`, #2550): the
      # credential, the model and the complete endpoint URL, and — since
      # upstream's `impl Wire for JevConfig` makes the configuration the wire —
      # the `POST` itself.
      #
      # The credential is a `Wire::Secret`, so a rendered or stored
      # configuration never states it.
      struct JevConfig
        # The credential, sent as `Authorization: Bearer`.
        getter token : Crig::Wire::Secret
        # The provider's model identifier.
        getter model : String
        # The complete endpoint URL, including `/v1/systemone`.
        getter endpoint : String

        def initialize(
          token : String | Crig::Wire::Secret = Crig::Wire::Secret.new,
          @model : String = JEV_DEFAULT_MODEL,
          @endpoint : String = JEV_ENDPOINT,
        )
          @token = token.is_a?(Crig::Wire::Secret) ? token : Crig::Wire::Secret.from(token)
        end

        # The credential from `JEV_TOKEN`, which must be non-blank (upstream's
        # `EnvError::Invalid` for an empty one).
        def self.from_env : self
          token = Crig::Client.env_required("JEV_TOKEN")
          if token.strip.empty?
            raise "JEV_TOKEN credential is empty"
          end
          new(token)
        end

        # Select the provider model identifier.
        def model(model : String) : self
          self.class.new(@token, model, @endpoint)
        end

        # Set the complete endpoint URL, including `/v1/systemone`.
        def with_endpoint(endpoint : String) : self
          self.class.new(@token, @model, endpoint)
        end

        # Re-supply the credential a reloaded configuration no longer carries.
        def with_token(token : String | Crig::Wire::Secret) : self
          self.class.new(token, @model, @endpoint)
        end

        # The stored form: no credential, the model and the endpoint.
        def to_json(json : JSON::Builder) : Nil
          json.object do
            json.field("token", @token)
            json.field("model", @model)
            json.field("endpoint", @endpoint)
          end
        end

        def self.from_json(string : String) : self
          JevConfig.from_json_value(JSON.parse(string))
        end

        def self.from_json_value(value : JSON::Any) : self
          object = value.as_h
          object.each_key do |key|
            next if %w[token model endpoint].includes?(key)

            raise ArgumentError.new("unknown field `#{key}` in a stored Jev configuration")
          end
          text = object["token"].as_s
          new(
            Crig::Wire::Secret.new(text == Crig::Wire::Secret::REDACTED ? "" : text),
            object["model"].as_s,
            object["endpoint"].as_s,
          )
        end
      end

      # The configuration is the wire (upstream's `impl Wire for JevConfig`).
      struct JevConfig
        include Crig::Wire::Wire

        alias Op = Crig::Providers::Typesafeai::Evaluation
        alias Frame = Crig::HttpClient::WireFrame

        include Crig::Wire::Document::Reassembling(Frame)

        # The document this wire's frames rebuild (upstream
        # `Wire::Reassembler`): none, unless the wire's operation has one to
        # rebuild (every completion wire names its own).
        def reassembler : Crig::Wire::Document::Reassemble(Frame)
          Crig::Wire::Document::Unreassembled(Frame).new
        end

        alias Payload = Crig::Wire::Encoded

        def describe : Crig::Wire::Descriptor
          Crig::Wire::Descriptor.new(PROVIDER_NAME).model(@model)
        end

        def encode(request : Op::Request, _mode : Crig::Wire::Mode) : Payload
          if @token.empty? || @model.strip.empty?
            raise Crig::EncodeError.request("credential and model must be nonempty")
          end

          body = JSON.build do |json|
            json.object do
              json.field "model", @model
              request.write_fields(json)
            end
          end

          target = begin
            URI.parse(@endpoint).request_target
          rescue ex
            raise Crig::EncodeError.request(ex)
          end
          http_request = begin
            HTTP::Request.new("POST", target)
          rescue ex : ArgumentError
            # A target Crystal will not put in a request line is a request this
            # wire cannot build, not a transport fault (upstream's
            # `EncodeError::request`).
            raise Crig::EncodeError.request(ex)
          end
          http_request.headers["Content-Type"] = "application/json"
          http_request.headers["Authorization"] = "Bearer #{@token.expose}"
          Crig::Wire::Encoded.new(
            http_request,
            Crig::HttpClient::Framing::Whole,
            request_id_header: JEV_REQUEST_ID_HEADER,
            route: "/v1/systemone",
            body: Crig::Wire::Body.new(body.to_slice),
          )
        end

        # One JSON document in, the reply's end out, the document kept as
        # `raw` (upstream's `Decoder = Json`).
        def decoder : Crig::Wire::Json(Op, Response, Writer)
          Crig::Wire::Json(Op, Response, Writer).new
        end
      end

      # The writer a Jev decoder fills.
      alias Writer = Crig::Wire::Out(
        Crig::Providers::Typesafeai::Evaluation,
        Crig::Wire::Infallible,
        Crig::Providers::Typesafeai::Response,
        Crig::Operation::Stamped(Crig::Providers::Typesafeai::Evaluation),
      )
    end
  end
end
