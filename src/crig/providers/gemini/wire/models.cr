require "http/client"
require "json"
require "uri"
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
require "../config"

module Crig
  module Providers
    module Gemini
      module Wire
        # The page size a listing asks for, which also guarantees the route
        # always carries a query string (upstream's `MAX_PAGE_SIZE`).
        MODELS_PAGE_SIZE = 1_000

        # The top-level keys a genuine `GET /v1beta/models` reply carries
        # (upstream `MODEL_PAGE_MARKERS`): a frame naming either must decode
        # fully or it is corrupt, and JSON naming neither is some other
        # endpoint's reply.
        MODEL_PAGE_MARKERS = ["models", "nextPageToken"]

        # One entry of a model page, as Gemini lists it (upstream
        # `ListModelEntry`): the resource name, the display fields and the
        # published token limits.
        struct ListModelEntry
          include JSON::Serializable

          getter name : String?
          @[JSON::Field(key: "displayName")]
          getter display_name : String?
          getter description : String?
          @[JSON::Field(key: "baseModelId")]
          getter base_model_id : String?
          @[JSON::Field(key: "inputTokenLimit")]
          getter input_token_limit : Int64?
          @[JSON::Field(key: "outputTokenLimit")]
          getter output_token_limit : Int64?

          # This entry as a model: a `baseModelId` when the page names one,
          # else the resource name without its `models/` prefix. An entry that
          # names no model is a page defect.
          def to_model : Crig::Model::Model
            base = @base_model_id.try(&.strip).to_s
            id = base.empty? ? Wire.normalize_model_id(@name || "") : base
            raise Crig::ProviderError.response("a Gemini model entry names no model id") unless id

            Crig::Model::Model.new(
              id,
              name: @display_name,
              description: @description,
              context_length: @input_token_limit.try(&.to_i32),
              max_output_tokens: @output_token_limit.try(&.to_i32),
            )
          end
        end

        # A page of the model list (upstream `ListModelsResponse`): the entries
        # and the cursor after them.
        struct ListModelsResponse
          include JSON::Serializable

          getter models : Array(ListModelEntry)?
          @[JSON::Field(key: "nextPageToken")]
          getter next_page_token : String?
        end

        # Gemini's resource name without its `models/` prefix (upstream
        # `normalize_gemini_model_id`): nil when nothing is left.
        def self.normalize_model_id(name : String) : String?
          trimmed = name.strip
          trimmed = trimmed.lchop("models/")
          trimmed.empty? ? nil : trimmed
        end

        # The listing path for `cursor`, with the page size the route always
        # sends (upstream `list_models_path`).
        def self.listing_path(cursor : String?) : String
          pairs = "pageSize=#{MODELS_PAGE_SIZE}"
          pairs = "#{pairs}&pageToken=#{URI::Params.encode({"" => cursor})[1..]}" if cursor
          "/v1beta/models?#{pairs}"
        end

        # The GenerateContent model-listing wire (upstream
        # `model_listing::Models`): `GET /v1beta/models` paged on
        # `nextPageToken`, credential in the query, framed whole. A listing
        # never streams, so both modes send the one request.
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
          getter provider : GeminiConfig

          def initialize(@provider : GeminiConfig)
          end

          def describe : Crig::Wire::Descriptor
            Crig::Wire::Descriptor.new(Crig::Providers::Gemini::PROVIDER_NAME)
          end

          def encode(cursor : Op::Request, _mode : Crig::Wire::Mode) : Payload
            target = URI.parse(@provider.uri(Wire.listing_path(cursor))).request_target
            Crig::Wire::Encoded.new(
              HTTP::Request.new("GET", target),
              Crig::HttpClient::Framing::Whole,
              route: "/v1beta/models",
            )
          end

          def decoder : ModelsDecoder
            ModelsDecoder.new
          end

          # The stored form (upstream's derive): the configuration, and nothing
          # else — the endpoint and the credential's placement are the
          # provider's.
          def to_json(json : JSON::Builder) : Nil
            json.object do
              json.field("provider") { @provider.to_json(json) }
            end
          end

          def self.from_json(string : String) : self
            new(GeminiConfig.from_json(JSON.parse(string)["provider"].to_json))
          end
        end

        # The Interactions family's model-listing wire (upstream
        # `model_listing::InteractionsModels`): the same route, with the
        # credential in an `x-goog-api-key` header so no key reaches the query.
        class InteractionsModels < Models
          def encode(cursor : Op::Request, _mode : Crig::Wire::Mode) : Payload
            target = URI.parse(@provider.interactions_uri(Wire.listing_path(cursor))).request_target
            request = HTTP::Request.new("GET", target)
            request.headers["x-goog-api-key"] = @provider.api_key.expose
            Crig::Wire::Encoded.new(
              request,
              Crig::HttpClient::Framing::Whole,
              route: "/v1beta/models",
            )
          end
        end

        # Decodes a page of the model list (upstream `ModelsDecoder`): a frame
        # naming a page marker must decode, any other body is skipped as
        # unknown, and the page folds into the models it listed plus the cursor
        # after them.
        class ModelsDecoder < Crig::Wire::Decoder(
          Crig::Operation::ModelListing,
          String,
          Crig::HttpClient::WireFrame,
          Crig::Wire::Out(
            Crig::Operation::ModelListing,
            Crig::Wire::Infallible,
            Crig::Operation::ModelPage,
            Crig::Operation::Whole(Crig::Operation::ModelListing),
          ),
        )
          alias Writer = Crig::Wire::Out(
            Crig::Operation::ModelListing,
            Crig::Wire::Infallible,
            Crig::Operation::ModelPage,
            Crig::Operation::Whole(Crig::Operation::ModelListing),
          )

          def classify(frame : Crig::HttpClient::WireFrame) : Crig::Wire::WireEvent(String)
            Crig::Providers::Internal::Wire.classify_marker_keyed_frame(
              frame.as_str,
              MODEL_PAGE_MARKERS,
            ) { |data| data }
          end

          def decode(event : String, writer : Writer) : Crig::Wire::Flow
            writer.end(decode_page(event))
          end

          # The page `payload` describes. An empty cursor is dropped rather
          # than re-sent, which would fetch the same page again.
          def decode_page(payload : String) : Crig::Operation::ModelPage
            page = ListModelsResponse.from_json(payload)
            models = (page.models || [] of ListModelEntry).map(&.to_model)
            cursor = page.next_page_token
            cursor = nil if cursor.try(&.empty?)

            Crig::Operation::ModelPage.new(Crig::ModelList.new(models), cursor)
          end
        end
      end
    end
  end
end
