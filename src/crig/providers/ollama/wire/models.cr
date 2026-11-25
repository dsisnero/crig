require "json"
require "../../../wire/wire"
require "../../../wire/encoded"
require "../../../wire/descriptor"
require "../../../wire/mode"
require "../../../wire/decoder"
require "../../../wire/operation"
require "../../../wire/flow"
require "../../../operation/model_listing"
require "../../../operation/model_page"
require "../../../model/listing"
require "../config"
require "../../internal/wire"

module Crig
  module Providers
    module Ollama
      module Wire
        # `GET /api/tags`'s reply (upstream `ListModelsResponse`): every
        # installed model, at once.
        struct ListModelsResponse
          # The installed models, in the daemon's own order.
          getter models : Array(ListModelEntry)

          def initialize(@models : Array(ListModelEntry) = [] of ListModelEntry)
          end

          def self.from_json_value(value : JSON::Any) : self
            new(
              (value["models"]?.try(&.as_a?) || [] of JSON::Any).map do |entry|
                ListModelEntry.from_json_value(entry)
              end
            )
          end
        end

        # One installed model (upstream `ListModelEntry`): the tag as the daemon
        # displays it, and the identifier a request addresses.
        struct ListModelEntry
          # The tag as the daemon displays it (`qwen3:4b`).
          getter name : String
          # The identifier a request addresses.
          getter model : String

          def initialize(@name : String, @model : String)
          end

          def self.from_json_value(value : JSON::Any) : self
            # A daemon that states no separate identifier addresses the tag.
            name = value["name"].as_s
            new(name, value["model"]?.try(&.as_s?) || name)
          end

          def to_model_info : Crig::Model::Model
            Crig::Model::Model.new(@model, @name)
          end
        end

        # The model-listing wire: `GET /api/tags`, unpaged (upstream `Models`,
        # #2538).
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

          # The daemon this wire speaks to.
          getter provider : OllamaConfig

          def initialize(@provider : OllamaConfig)
          end

          def describe : Crig::Wire::Descriptor
            Crig::Wire::Descriptor.new(Ollama::PROVIDER_NAME)
          end

          # The catalogue is one page, so a cursor never follows.
          def encode(_cursor : Op::Request, _mode : Crig::Wire::Mode) : Payload
            Crig::Wire::Encoded.new(
              @provider.request("GET", "/api/tags"),
              Crig::HttpClient::Framing::Whole,
              route: "/api/tags",
              body: Crig::Wire::Body.empty,
            )
          end

          def decoder : ModelsDecoder
            ModelsDecoder.new
          end
        end

        # Decodes `GET /api/tags` (upstream `ModelsDecoder`, #2538). The daemon
        # answers with every installed model at once, so there is no cursor to
        # follow.
        class ModelsDecoder < Crig::Wire::Decoder(
          Crig::Operation::ModelListing,
          ListModelsResponse,
          Crig::HttpClient::WireFrame,
          Crig::Wire::Out(
            Crig::Operation::ModelListing,
            Crig::Wire::Infallible,
            Crig::Operation::ModelPage,
            Crig::Operation::Whole(Crig::Operation::ModelListing),
          ),
        )
          def classify(frame : Crig::HttpClient::WireFrame) : Crig::Wire::WireEvent(ListModelsResponse)
            Crig::Providers::Internal::Wire.classify_marker_keyed_frame(frame.as_str, ["models"]) do |json|
              ListModelsResponse.from_json_value(JSON.parse(json))
            end
          end

          def decode(
            event : ListModelsResponse,
            writer : Crig::Wire::Out(
              Crig::Operation::ModelListing,
              Crig::Wire::Infallible,
              Crig::Operation::ModelPage,
              Crig::Operation::Whole(Crig::Operation::ModelListing),
            ),
          ) : Crig::Wire::Flow
            models = event.models.map(&.to_model_info)
            writer.end(Crig::Operation::ModelPage.new(Crig::ModelList.new(models), nil))
          end
        end
      end
    end
  end
end
