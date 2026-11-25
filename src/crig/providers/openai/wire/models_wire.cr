require "json"
require "http/client"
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
require "../config"

module Crig
  module Providers
    module OpenAI
      module Wire
        # OpenRouter's per-entry routing block. Only the output ceiling is
        # read; the rest of the block is routing detail the model shape has no
        # slot for.
        struct TopProvider
          include JSON::Serializable

          getter max_completion_tokens : Int32?

          def initialize(@max_completion_tokens : Int32? = nil)
          end
        end

        # Model-list entry with a required `id` and optional metadata
        # (upstream `wire::ModelEntry`, #2538). Context length prefers
        # `context_window`, then `context_length`, then `max_context_length`;
        # top-level output limits take precedence over `top_provider`'s.
        struct ModelEntry
          include JSON::Serializable

          getter id : String
          getter name : String?
          getter description : String?
          # Mistral labels the model kind `type` (`base`, `fine-tuned`).
          @[JSON::Field(key: "type")]
          getter kind : String?
          getter created : Int64?
          getter owned_by : String?
          getter context_window : Int32?
          getter context_length : Int32?
          getter max_context_length : Int32?
          getter max_completion_tokens : Int32?
          getter top_provider : TopProvider?

          def initialize(
            @id : String,
            @name : String? = nil,
            @description : String? = nil,
            @kind : String? = nil,
            @created : Int64? = nil,
            @owned_by : String? = nil,
            @context_window : Int32? = nil,
            @context_length : Int32? = nil,
            @max_context_length : Int32? = nil,
            @max_completion_tokens : Int32? = nil,
            @top_provider : TopProvider? = nil,
          )
          end

          # This entry as the shared model shape.
          def to_model_info : Crig::Model::Model
            Crig::Model::Model.new(
              id: @id,
              name: @name,
              description: @description,
              type: @kind,
              created_at: @created,
              owned_by: @owned_by,
              context_length: @context_window || @context_length || @max_context_length,
              max_output_tokens: @max_completion_tokens || @top_provider.try(&.max_completion_tokens),
            )
          end
        end

        # The `{ "data": [...] }` envelope.
        struct ModelsReply
          include JSON::Serializable

          getter data : Array(ModelEntry)

          def initialize(@data : Array(ModelEntry) = [] of ModelEntry)
          end
        end

        # The model-listing wire (upstream `providers::openai::wire::Models`,
        # #2538): one `GET` whose reply is the whole catalogue.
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

          # Which provider, and how to reach it.
          getter provider : OpenAIConfig
          # Headers the calling client stamps onto the request, after the
          # dialect's own (a gateway's identity envelope).
          getter headers : Hash(String, String)

          def initialize(@provider : OpenAIConfig, @headers : Hash(String, String) = {} of String => String)
          end

          # Stamp the calling client's headers onto the request this wire
          # builds (upstream's per-client default headers).
          def with_headers(headers : Hash(String, String)) : self
            Models.new(@provider, headers)
          end

          def describe : Crig::Wire::Descriptor
            Crig::Wire::Descriptor.new(@provider.dialect.name)
          end

          # The stored form (upstream's derive): the configuration, and nothing
          # else. A calling client's identity headers are not part of it.
          def to_json(json : JSON::Builder) : Nil
            json.object { json.field("provider") { @provider.to_json(json) } }
          end

          # The listing a stored document describes.
          def self.from_json(string : String) : self
            new(OpenAIConfig.from_json_value(JSON.parse(string)["provider"]))
          end

          # The catalogue is one page, so a cursor never follows.
          def encode(_cursor : Op::Request, _mode : Crig::Wire::Mode) : Payload
            target = URI.parse(@provider.uri(@provider.dialect.quirks.models_path)).request_target
            http_request = HTTP::Request.new("GET", target)
            @provider.authenticate.each { |name, value| http_request.headers[name] = value }
            @provider.apply_modality_envelope(http_request)
            @headers.each { |name, value| http_request.headers[name] = value }
            Crig::Wire::Encoded.new(
              http_request,
              Crig::HttpClient::Framing::Whole,
              request_id_header: @provider.dialect.request_id_header,
              route: @provider.dialect.quirks.models_path,
            )
          end

          def decoder : ModelsDecoder
            ModelsDecoder.new
          end
        end

        # Decodes a complete model catalogue without pagination (upstream
        # `wire::ModelsDecoder`).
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
            models = event.data.map(&.to_model_info)
            writer.end(Crig::Operation::ModelPage.new(Crig::ModelList.new(models), nil))
          end
        end
      end
    end
  end
end
