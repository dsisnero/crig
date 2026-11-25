require "json"
require "http/client"
require "./embedding_quirks"
require "../../../embeddings/embedding"
require "../../../embeddings/embedding_response"
require "../../../wire/wire"
require "../../../wire/encoded"
require "uri"
require "../../../wire/descriptor"
require "../../../wire/capabilities"
require "../../../wire/mode"
require "../../../wire/decoder"
require "../../../wire/flow"
require "../../../wire/out"
require "../../../encode_error"
require "../../../wire/reply"
require "../../../operation/embedding"
require "../../internal/embedding_projection"
require "../../internal/wire"
require "../config"

module Crig
  module Providers
    module OpenAI
      module Wire
        # The embeddings wire (upstream `providers::openai::wire::Embeddings`,
        # #2538): a batch of documents in, their vectors out.
        #
        # The dialect decides what the endpoint accepts — the batch limit, the
        # field a width goes in, whether usage is guaranteed, and which widths
        # each documented model honours — and the operation's fold zips the
        # reply's vectors onto the documents the request carried, which are not
        # on the wire.
        class Embeddings
          include Crig::Wire::Wire

          alias Op = Crig::Operation::Embedding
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
          # The embedding model.
          getter model : String
          # The width the caller asked for, when they named one rather than
          # taking the model's default.
          getter ndims : Int32?
          # The encoding the caller asked the provider to answer in.
          getter encoding_format : ::Crig::Providers::OpenAI::EncodingFormat?
          # The end-user identifier the provider attributes the call to.
          getter user : String?
          # Headers the calling client stamps onto the request, after the
          # dialect's own (a gateway's identity envelope).
          getter headers : Hash(String, String)

          def initialize(
            @provider : OpenAIConfig,
            @model : String,
            @ndims : Int32? = nil,
            @encoding_format : ::Crig::Providers::OpenAI::EncodingFormat? = nil,
            @user : String? = nil,
            @headers : Hash(String, String) = {} of String => String,
          )
          end

          # Stamp the calling client's headers onto every request this wire
          # builds (upstream's per-client default headers).
          def with_headers(headers : Hash(String, String)) : self
            Embeddings.new(@provider, @model, @ndims, @encoding_format, @user, headers)
          end

          # Ask the provider to answer in `encoding_format`.
          def with_encoding_format(encoding_format : ::Crig::Providers::OpenAI::EncodingFormat) : self
            Embeddings.new(@provider, @model, @ndims, encoding_format, @user, @headers)
          end

          # Ask the provider for vectors of `ndims` dimensions.
          def with_ndims(ndims : Int32?) : self
            Embeddings.new(@provider, @model, ndims, @encoding_format, @user, @headers)
          end

          # Attribute the call to an end user.
          def with_user(user : String) : self
            Embeddings.new(@provider, @model, @ndims, @encoding_format, user, @headers)
          end

          # What this wire says about itself: the provider, the model, and the
          # batch limit and width the reply is measured against. Only an
          # explicit nonzero declaration permits reply-width mismatch checks.
          def describe : Crig::Wire::Descriptor
            Crig::Wire::Descriptor.new(@provider.dialect.name)
              .model(@model)
              .capabilities(
                Crig::Wire::Capabilities.embedding(quirks.max_documents, resolved_ndims).declaring(@ndims)
              )
          end

          def encode(request : Op::Request, _mode : Crig::Wire::Mode) : Payload
            if @encoding_format == ::Crig::Providers::OpenAI::EncodingFormat::Base64
              raise Crig::EncodeError.request(
                "Rig cannot decode #{@provider.dialect.name} embedding responses encoded as `base64`"
              )
            end
            if !@encoding_format.nil? && !quirks.supports_encoding_format?
              raise unsupported_parameter("encoding_format")
            end
            raise unsupported_parameter("user") if !@user.nil? && !quirks.supports_user?
            refuse_unhonourable_width

            body = JSON.build do |json|
              json.object do
                json.field "input" do
                  json.array { request.each { |document| json.string(document) } }
                end
                json.field "model", @model if quirks.sends_model_field?
                if width = requested_width
                  json.field width[0], width[1]
                end
                json.field "encoding_format", @encoding_format.to_s.downcase if @encoding_format
                json.field "user", @user if @user
              end
            end
            # Crystal's request carries the request target; the host lives with
            # the transport that opens the connection.
            http_request = HTTP::Request.new("POST", URI.parse(@provider.uri(quirks_path, deployment)).request_target)
            http_request.headers["Content-Type"] = "application/json"
            @provider.authenticate.each { |name, value| http_request.headers[name] = value }
            @provider.apply_modality_envelope(http_request)
            @headers.each { |name, value| http_request.headers[name] = value }
            Crig::Wire::Encoded.new(
              http_request,
              Crig::HttpClient::Framing::Whole,
              request_id_header: @provider.dialect.request_id_header,
              route: quirks_path,
              body: Crig::Wire::Body.new(body.to_slice),
              projection: Crig::Providers::Internal::EmbeddingProjection::PROJECT,
            )
          end

          # The stored form (upstream's derive): the configuration, the model
          # and the per-wire defaults, with an absent one kept as null. A
          # calling client's identity headers are not part of it — a session
          # token is a credential.
          def to_json(json : JSON::Builder) : Nil
            json.object do
              json.field("provider") { @provider.to_json(json) }
              json.field("model", @model)
              json.field("ndims", @ndims)
              json.field("encoding_format", @encoding_format.try(&.to_wire))
              json.field("user", @user)
            end
          end

          # The wire a stored document describes.
          def self.from_json(string : String) : self
            value = JSON.parse(string)
            new(
              OpenAIConfig.from_json_value(value["provider"]),
              value["model"].as_s,
              ndims: value["ndims"]?.try(&.as_i?).try(&.to_i32),
              encoding_format: value["encoding_format"]?.try(&.as_s?).try do |name|
                EncodingFormat.from_wire?(name) ||
                  raise ArgumentError.new("unknown encoding format `#{name}` in a stored embeddings wire")
              end,
              user: value["user"]?.try(&.as_s?),
            )
          end

          def decoder : EmbeddingsDecoder
            EmbeddingsDecoder.new(quirks.requires_usage?, @provider.dialect.name, @model)
          end

          # The dialect's embedding policy.
          private def quirks : EmbeddingQuirks
            @provider.dialect.quirks.embedding
          end

          private def quirks_path : String
            @provider.dialect.quirks.embeddings_path
          end

          # Azure addresses the deployment in the URL; every other dialect
          # sends the model in the body.
          private def deployment : String?
            @model unless quirks.sends_model_field?
          end

          # This model's width contract on this dialect, or nil for a model the
          # dialect does not document.
          private def model_width : ModelWidth?
            quirks.width_of(@model)
          end

          # The width from the caller, the dialect table, then the shared model
          # table; zero when all are absent.
          private def resolved_ndims : Int32
            @ndims || model_width.try(&.default) || ::Crig::Providers::OpenAI.model_dimensions_from_identifier(@model) || 0
          end

          private def unsupported_parameter(parameter : String) : Crig::EncodeError
            Crig::EncodeError.request(
              "#{@provider.dialect.name} embeddings do not support the `#{parameter}` parameter"
            )
          end

          private def invalid_parameter(requirement : String, parameter : String) : Crig::EncodeError
            Crig::EncodeError.request(
              "#{@provider.dialect.name} embeddings require `#{parameter}` #{requirement}"
            )
          end

          # Refuse a declared width the dialect cannot honour. A dialect that
          # reads no width field has nothing to refuse, and a model it does not
          # document leaves the caller's number to the provider.
          private def refuse_unhonourable_width : Nil
            parameter = quirks.dimensions.field
            return if parameter.nil?

            declared = @ndims
            return if declared.nil?

            if declared == 0
              return if quirks.refuse_zero_width.nil?

              raise invalid_parameter(quirks.refuse_zero_width.as(String), parameter)
            end

            width = model_width
            return if width.nil?
            return if width.default == declared

            case width.accepted.kind
            when .fixed?
              raise unsupported_parameter(parameter)
            when .range?
              return if width.accepted.includes?(declared)

              raise invalid_parameter(width.accepted.requirement, parameter)
            end
          end

          # The width to send, in the field this dialect spells it with.
          #
          # OpenAI's legacy Ada model accepts no width, and `llama-server`
          # reads no width field, so neither is sent one; and at a documented
          # model's native width nothing is sent, because the vector is
          # identical either way.
          private def requested_width : Tuple(String, Int32)?
            field = quirks.dimensions.field
            return if field.nil?
            return if @model == ::Crig::Providers::OpenAI::TEXT_EMBEDDING_ADA_002

            ndims = resolved_ndims
            return if ndims == 0
            return if model_width.try(&.default) == ndims

            {field, ndims}
          end
        end

        # Decodes embedding vectors and usage, enforcing the dialect's usage
        # requirement (upstream `wire::EmbeddingsDecoder`).
        class EmbeddingsDecoder < Crig::Wire::Decoder(
          Crig::Operation::Embedding,
          ::Crig::Providers::OpenAI::CompatibleEmbeddingResponse,
          Crig::HttpClient::WireFrame,
          Crig::Wire::Out(
            Crig::Operation::Embedding,
            Crig::Wire::Infallible,
            ::Crig::Embeddings::EmbeddingResponse,
            Crig::Operation::Embedding::Fold,
          ),
        )
          def initialize(@requires_usage : Bool, @provider : String, @model : String)
          end

          def classify(frame : Crig::HttpClient::WireFrame) : Crig::Wire::WireEvent(::Crig::Providers::OpenAI::CompatibleEmbeddingResponse)
            Crig::Providers::Internal::Wire.classify_untyped_line(frame.as_str.to_slice) do |json|
              ::Crig::Providers::OpenAI::CompatibleEmbeddingResponse.from_json(json)
            end
          end

          def decode(
            event : ::Crig::Providers::OpenAI::CompatibleEmbeddingResponse,
            writer : Crig::Wire::Out(
              Crig::Operation::Embedding,
              Crig::Wire::Infallible,
              ::Crig::Embeddings::EmbeddingResponse,
              Crig::Operation::Embedding::Fold,
            ),
          ) : Crig::Wire::Flow
            usage = event.usage
            if usage.nil? && @requires_usage
              raise Crig::ProviderError.response(
                "#{@provider} embedding response omitted required usage"
              )
            end
            # `document` is joined on by the operation's fold, which is the only
            # place that still holds the request's inputs.
            embeddings = event.data.map do |datum|
              ::Crig::Embeddings::Embedding.new("", datum.embedding)
            end
            model = event.model.empty? ? @model : event.model
            writer.end(
              ::Crig::Embeddings::EmbeddingResponse.new(
                embeddings,
                usage.try(&.to_crig_usage) || Crig::Completion::Usage.new,
                model: model,
              )
            )
          end
        end
      end
    end
  end
end
