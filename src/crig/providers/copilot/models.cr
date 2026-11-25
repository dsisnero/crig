require "json"
require "http/client"
require "uri"
require "../../model/listing"
require "../../wire/wire"
require "../../wire/encoded"
require "../../wire/descriptor"
require "../../wire/mode"
require "../../wire/decoder"
require "../../wire/flow"
require "../../wire/out"
require "../../operation/model_listing"
require "../../operation/model_page"
require "../internal/wire"
require "../openai/config"

module Crig
  module Providers
    module Copilot
      # The endpoint returning the whole catalogue (upstream
      # `MODEL_LISTING_PATH`).
      MODEL_LISTING_PATH = "/models"

      # The modality block a catalogue entry nests under `capabilities.type`
      # (upstream `ModelEntryCapabilities`).
      struct ModelEntryCapabilities
        include JSON::Serializable

        @[JSON::Field(key: "type")]
        getter kind : String?

        def initialize(@kind : String? = nil)
        end
      end

      # One catalogue entry (upstream `ModelEntry`): the model identity, the
      # vendor behind it and the modality its capabilities state.
      struct ModelEntry
        include JSON::Serializable

        getter id : String
        getter name : String?
        getter vendor : String?
        getter capabilities : ModelEntryCapabilities?

        def initialize(
          @id : String,
          @name : String? = nil,
          @vendor : String? = nil,
          @capabilities : ModelEntryCapabilities? = nil,
        )
        end

        # This entry as the shared model shape: Copilot names the vendor
        # `vendor` and the modality `capabilities.type`, where the shared
        # listing expects `owned_by` and `type`.
        def to_model_info : Crig::Model::Model
          Crig::Model::Model.new(
            @id,
            name: @name,
            type: @capabilities.try(&.kind),
            owned_by: @vendor,
          )
        end
      end

      # The `{ "data": [...] }` envelope (upstream `ModelsReply`).
      struct ModelsReply
        include JSON::Serializable

        getter data : Array(ModelEntry)

        def initialize(@data : Array(ModelEntry) = [] of ModelEntry)
        end

        # The catalogue as normalized models.
        def to_models : Array(Crig::Model::Model)
          @data.map(&.to_model_info)
        end
      end

      # Copilot's model-listing wire (upstream `Copilot::Models`): one `GET`
      # whose reply is the whole catalogue, carrying the editor envelope the
      # API answers a request without to with a 400.
      class Models
        include Crig::Wire::Wire

        alias Op = Crig::Operation::ModelListing
        alias Frame = Crig::HttpClient::WireFrame

        include Crig::Wire::Document::Reassembling(Frame)

        # The document this wire's frames rebuild (upstream
        # `Wire::Reassembler`): none, unless the wire's operation has one to
        # rebuild (every completion wire names its own).
        def reassembler : Crig::Wire::Document::Reassemble(Frame)
          Crig::Wire::Document::Unreassembled(Frame).new
        end

        alias Payload = Crig::Wire::Encoded

        # Which Copilot, and how to reach it.
        getter provider : Crig::Providers::OpenAI::OpenAIConfig
        # The editor envelope the calling client stamps onto the request.
        getter headers : Hash(String, String)

        def initialize(@provider : Crig::Providers::OpenAI::OpenAIConfig, @headers : Hash(String, String) = {} of String => String)
        end

        # Stamp the calling client's headers onto the request this wire builds.
        def with_headers(headers : Hash(String, String)) : self
          Models.new(@provider, headers)
        end

        def describe : Crig::Wire::Descriptor
          Crig::Wire::Descriptor.new(@provider.dialect.name)
        end

        # The catalogue is one page, so a cursor never follows.
        def encode(_cursor : Op::Request, _mode : Crig::Wire::Mode) : Payload
          target = URI.parse(@provider.uri(MODEL_LISTING_PATH)).request_target
          http_request = HTTP::Request.new("GET", target)
          http_request.headers["content-type"] = "application/json"
          @provider.authenticate.each { |name, value| http_request.headers[name] = value }
          @headers.each { |name, value| http_request.headers[name] = value }
          Crig::Wire::Encoded.new(
            http_request,
            Crig::HttpClient::Framing::Whole,
            request_id_header: @provider.dialect.request_id_header,
            route: MODEL_LISTING_PATH,
          )
        end

        def decoder : ModelsDecoder
          ModelsDecoder.new
        end
      end

      # Decodes Copilot's catalogue without pagination (upstream
      # `Copilot::ModelsDecoder`).
      class ModelsDecoder < Crig::Wire::Decoder(
        Crig::Operation::ModelListing,
        ModelsReply,
        Crig::HttpClient::WireFrame,
        Crig::Wire::Out(
          Crig::Operation::ModelListing,
          Crig::Wire::Infallible,
          Crig::Operation::ModelPage,
          Crig::Operation::Whole(Crig::Operation::ModelListing),
        ),
      )
        def classify(frame : Crig::HttpClient::WireFrame) : Crig::Wire::WireEvent(ModelsReply)
          Crig::Providers::Internal::Wire.classify_untyped_line(frame.as_str.to_slice) do |json|
            ModelsReply.from_json(json)
          end
        end

        def decode(
          event : ModelsReply,
          writer : Crig::Wire::Out(
            Crig::Operation::ModelListing,
            Crig::Wire::Infallible,
            Crig::Operation::ModelPage,
            Crig::Operation::Whole(Crig::Operation::ModelListing),
          ),
        ) : Crig::Wire::Flow
          writer.end(Crig::Operation::ModelPage.new(Crig::ModelList.new(event.to_models), nil))
        end
      end
    end
  end
end
