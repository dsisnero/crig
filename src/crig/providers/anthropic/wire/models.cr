require "http/client"
require "json"
require "uri"
require "../../../model/listing"
require "../../../wire/wire"
require "../../../wire/encoded"
require "../../../wire/descriptor"
require "../../../wire/mode"
require "../../../wire/decoder"
require "../../../wire/flow"
require "../../../wire/out"
require "../../../operation/model_listing"
require "../../../operation/model_page"
require "../../internal/wire"
require "./dialects"

module Crig
  module Providers
    module Anthropic
      module Wire
        # One entry of `GET /v1/models` (upstream `wire::ModelEntry`).
        struct ModelEntry
          include JSON::Serializable

          getter id : String
          getter display_name : String

          def initialize(@id : String, @display_name : String)
          end

          # This entry as the shared model shape.
          def to_model_info : Crig::Model::Model
            Crig::Model::Model.new(id: @id, name: @display_name)
          end
        end

        # One page of `GET /v1/models`, with the cursor Anthropic names
        # (upstream `wire::ModelsPage`).
        struct ModelsPage
          include JSON::Serializable

          getter data : Array(ModelEntry)
          getter? has_more : Bool
          getter last_id : String?

          def initialize(
            @data : Array(ModelEntry) = [] of ModelEntry,
            @has_more : Bool = false,
            @last_id : String? = nil,
          )
          end

          # The page after this one, when the provider named one that can
          # actually advance.
          def next_cursor : String?
            cursor = @last_id
            return unless has_more? && cursor
            cursor.empty? ? nil : cursor
          end
        end

        # The model-listing wire (upstream `providers/anthropic/wire.rs::Models`,
        # #2538): `GET {base_url}/v1/models`, one page per call, addressed after
        # `after_id` when the previous page named a cursor.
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

          # The provider this wire speaks to.
          getter provider : AnthropicConfig

          def initialize(@provider : AnthropicConfig)
          end

          def describe : Crig::Wire::Descriptor
            Crig::Wire::Descriptor.new(@provider.dialect.name)
          end

          # The stored form (upstream's derive): the configuration, and nothing
          # else — the endpoint and headers are the dialect's.
          def to_json(json : JSON::Builder) : Nil
            json.object { json.field("provider") { @provider.to_json(json) } }
          end

          # The listing a stored document describes.
          def self.from_json(string : String) : self
            new(AnthropicConfig.from_json_value(JSON.parse(string)["provider"]))
          end

          def encode(cursor : Op::Request, _mode : Crig::Wire::Mode) : Payload
            target = URI.parse(request_uri(cursor)).request_target
            http_request = HTTP::Request.new("GET", target)
            @provider.headers.each { |name, value| http_request.headers[name] = value }
            Crig::Wire::Encoded.new(
              http_request,
              Crig::HttpClient::Framing::Whole,
              request_id_header: @provider.dialect.request_id_header,
              route: "/v1/models",
            )
          end

          def decoder : ModelsDecoder
            ModelsDecoder.new
          end

          # The page's URI: the model list, after the cursor when there is one.
          private def request_uri(cursor : String?) : String
            root = "#{@provider.base_url}/v1/models"
            return root unless cursor

            separator = root.includes?('?') ? "&" : "?"
            "#{root}#{separator}after_id=#{URI.encode_path_segment(cursor)}"
          end
        end

        # The writer a listing decoder fills (upstream `Out<'id, ModelListing>`).
        alias ModelsOut = Crig::Wire::Out(
          Crig::Operation::ModelListing,
          Crig::Wire::Infallible,
          Crig::Operation::ModelPage,
          Crig::Operation::Whole(Crig::Operation::ModelListing),
        )

        # Decodes `GET /v1/models` and the cursor Anthropic names (upstream
        # `wire::ModelsDecoder`): the frame is a page when it carries `data`,
        # and the cursor is followed only when the page says there is more and
        # names a non-empty one.
        class ModelsDecoder < Crig::Wire::Decoder(
          Crig::Operation::ModelListing,
          ModelsPage,
          Crig::HttpClient::WireFrame,
          ModelsOut,
        )
          def classify(frame : Crig::HttpClient::WireFrame) : Crig::Wire::WireEvent(ModelsPage)
            Crig::Providers::Internal::Wire.classify_marker_keyed_frame(frame.as_str, ["data"]) do |json|
              ModelsPage.from_json(json)
            end
          end

          def decode(event : ModelsPage, writer : ModelsOut) : Crig::Wire::Flow
            models = event.data.map(&.to_model_info)
            writer.end(
              Crig::Operation::ModelPage.new(Crig::ModelList.new(models), event.next_cursor),
            )
          end
        end
      end
    end
  end
end
