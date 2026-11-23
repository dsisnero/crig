require "./vector_store/request"
require "./vector_store/sql_condition"
require "./vector_store/builder"
require "./vector_store/in_memory_store"
require "./vector_store/lsh"
require "./vector_store/vectorize"

module Crig
  module VectorStore
    struct IndexStrategy
      enum Kind
        BruteForce
        LSH
      end

      getter kind : Kind
      getter num_tables : Int32?
      getter num_hyperplanes : Int32?

      def initialize(@kind : Kind = Kind::BruteForce, @num_tables : Int32? = nil, @num_hyperplanes : Int32? = nil)
      end

      def self.brute_force : self
        new
      end

      def self.lsh(num_tables : Int32, num_hyperplanes : Int32) : self
        new(Kind::LSH, num_tables, num_hyperplanes)
      end

      def brute_force? : Bool
        @kind.brute_force?
      end

      def lsh? : Bool
        @kind.lsh?
      end
    end

    class VectorStoreError < Exception
      enum Kind
        EmbeddingError
        JsonError
        DatastoreError
        FilterError
        MissingIdError
        HttpError
        ExternalApiError
        SamplesOutOfRange
        BuilderError
        Other
      end

      getter kind : Kind
      getter source_error : Exception?
      getter status_code : Int32?
      getter detail : String?
      # A backend's sample ceiling, from `samples_out_of_range`.
      getter requested : UInt64?
      getter max : UInt64?

      def initialize(
        @kind : Kind = Kind::Other,
        message : String? = nil,
        @source_error : Exception? = nil,
        @status_code : Int32? = nil,
        @detail : String? = nil,
        @requested : UInt64? = nil,
        @max : UInt64? = nil,
      )
        super(message || build_message)
      end

      def self.embedding_error(error : Exception) : self
        new(Kind::EmbeddingError, source_error: error)
      end

      def self.json_error(error : Exception) : self
        new(Kind::JsonError, source_error: error)
      end

      def self.datastore_error(error : Exception) : self
        new(Kind::DatastoreError, source_error: error)
      end

      def self.filter_error(error : Exception) : self
        new(Kind::FilterError, source_error: error)
      end

      def self.missing_id(id : String) : self
        new(Kind::MissingIdError, detail: id)
      end

      def self.http_error(error : Exception) : self
        new(Kind::HttpError, source_error: error)
      end

      def self.external_api_error(status_code : Int32, detail : String) : self
        new(Kind::ExternalApiError, status_code: status_code, detail: detail)
      end

      def self.builder_error(detail : String) : self
        new(Kind::BuilderError, detail: detail)
      end

      # The requested sample count exceeds what the backend can express
      # (upstream `VectorStoreError::SamplesOutOfRange`, v0.44.0's replacement
      # for the builder-string failure the field carried).
      def self.samples_out_of_range(requested : UInt64, max : UInt64) : self
        new(Kind::SamplesOutOfRange, requested: requested, max: max)
      end

      private def build_message : String
        case @kind
        when Kind::EmbeddingError
          "Embedding error: #{source_message}"
        when Kind::JsonError
          "Json error: #{source_message}"
        when Kind::DatastoreError
          "Datastore error: #{source_message}"
        when Kind::FilterError
          "Filter error: #{source_message}"
        when Kind::MissingIdError
          "Missing Id: #{@detail}"
        when Kind::HttpError
          "HTTP request error: #{source_message}"
        when Kind::ExternalApiError
          "External call to API returned an error. Error code: #{@status_code} Message: #{@detail}"
        when Kind::SamplesOutOfRange
          "Requested #{@requested} samples, but this vector store returns at most #{@max}"
        when Kind::BuilderError
          "Error while building VectorSearchRequest: #{@detail}"
        else
          @detail || source_message
        end
      end

      private def source_message : String
        @source_error.try(&.message) || @source_error.to_s
      end

      # How this failure reports (upstream `ErrorReport::from(&VectorStoreError)`):
      # each variant classifies as its own kind, and a store's own reply keeps
      # the status, body and headers a caller needs, retryable by the shared
      # status table.
      def report : Crig::ErrorReport
        case @kind
        in .embedding_error?
          embedding_report
        in .json_error?
          build_report(Crig::ErrorKind::Json)
        in .datastore_error?
          build_report(Crig::ErrorKind::Provider)
        in .filter_error?, .samples_out_of_range?, .builder_error?
          build_report(Crig::ErrorKind::Request)
        in .missing_id_error?
          build_report(Crig::ErrorKind::Response)
        in .http_error?
          http_report
        in .external_api_error?
          external_api_report
        in .other?
          build_report(Crig::ErrorKind::Other)
        end
      end

      # A wrapped embedding failure keeps the inner failure's classification
      # (kind, status, retryability) and states what the store was doing: its
      # own message, and its own source chain.
      private def embedding_report : Crig::ErrorReport
        base = case inner = @source_error
               when Crig::ProviderError
                 inner.report
               when Crig::VectorStoreError
                 inner.report
               when Nil
                 Crig::ErrorReport.new(Crig::ErrorKind::Other, message.to_s)
               else
                 Crig::ErrorReport.new(
                   Crig::ErrorKind::Other,
                   inner.message || inner.class.name,
                   source_chain: Crig::ErrorReport.source_chain(inner),
                 )
               end
        base.with_message(message.to_s).with_source_chain(Crig::ErrorReport.source_chain(@source_error))
      end

      # A transport failure: a rejected reply keeps its status, body and
      # headers as the provider's response; a reply-less failure is `Http` and
      # keeps the transport's retry verdict.
      private def http_report : Crig::ErrorReport
        transport = @source_error.as?(Crig::HttpClient::Error)
        retryable = transport ? Crig::ProviderError.transient_transport(transport) : false
        if transport && (status = transport.non_success_status)
          response = Crig::ProviderResponseError.new(
            status: status,
            body: transport.non_success_body || "",
          ).with_headers(transport.non_success_headers)
          return build_report(Crig::ErrorKind::ProviderResponse, retryable: retryable, response: response)
        end

        build_report(Crig::ErrorKind::Http, retryable: retryable)
      end

      # A store's own non-2xx reply: the server answered, so the status
      # classifies it and its retryability, like any provider reply.
      private def external_api_report : Crig::ErrorReport
        status = @status_code || 0
        response = Crig::ProviderResponseError.new(status: status, body: @detail || "")
        build_report(
          Crig::ErrorKind::ProviderResponse,
          retryable: Crig::ProviderError.retryable_status(status),
          response: response,
        )
      end

      private def build_report(
        kind : Crig::ErrorKind,
        retryable : Bool = false,
        response : Crig::ProviderResponseError? = nil,
      ) : Crig::ErrorReport
        Crig::ErrorReport.new(
          kind,
          message.to_s,
          retryable: retryable,
          code: response.try(&.machine_code),
          http_status: response.try(&.status),
          refusal: response.try(&.refusal?) == true,
          source_chain: Crig::ErrorReport.source_chain(@source_error),
          provider_response: response,
        )
      end
    end

    class BuilderError < VectorStoreError
      def initialize(detail : String)
        super(Kind::BuilderError, detail: detail)
      end
    end

    struct VectorStoreOutput
      include JSON::Serializable

      getter score : Float64
      getter id : String
      getter document : JSON::Any

      def initialize(@score : Float64, @id : String, @document : JSON::Any)
      end
    end

    def self.prune_document(document : JSON::Any) : JSON::Any?
      object = document.as_h?
      array = document.as_a?

      if object
        pruned = {} of String => JSON::Any
        object.each do |key, value|
          candidate = prune_document(value)
          pruned[key] = candidate if candidate
        end
        JSON.parse(pruned.to_json)
      elsif array
        return if array.size > 400

        pruned = array.compact_map do |value|
          prune_document(value)
        end
        JSON.parse(pruned.to_json)
      else
        document
      end
    end
  end

  alias BuilderError = VectorStore::BuilderError
  alias IndexStrategy = VectorStore::IndexStrategy
  alias InMemoryVectorIndex = VectorStore::InMemoryVectorIndex
  alias InMemoryVectorStore = VectorStore::InMemoryVectorStore
  alias InMemoryVectorStoreBuilder = VectorStore::InMemoryVectorStoreBuilder
  alias LSH = VectorStore::LSH
  alias LSHIndex = VectorStore::LSHIndex
  alias TopNResults = VectorStore::TopNResults
  alias SqlCondition = VectorStore::SqlCondition
  alias VectorSearchRequest = VectorStore::VectorSearchRequest(VectorStore::Filter(JSON::Any))
  alias VectorSearchRequestBuilder = VectorStore::VectorSearchRequestBuilder(VectorStore::Filter(JSON::Any))
  alias VectorStoreOutput = VectorStore::VectorStoreOutput
  alias VectorStoreError = VectorStore::VectorStoreError
  alias VectorStoreIndex = VectorStore::VectorStoreIndex
  alias Filter = VectorStore::Filter(JSON::Any)
  alias FilterError = VectorStore::FilterError
end
