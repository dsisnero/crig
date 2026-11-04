require "../completion/provider_capabilities"
require "../provider_error"

module Crig
  module Wire
    # What a runtime accounts for about a model (upstream `wire::Capabilities`,
    # #2613). Each field matters to the operations that name it and is left at
    # its default by the others.
    struct Capabilities
      # What a completion provider composes.
      getter completion : Crig::Completion::ProviderCapabilities
      # The most documents one embedding or reranking request takes.
      getter max_documents : Int32
      # The dimensionality of the returned vectors. Zero is unknown.
      getter ndims : Int32
      # The embedding width the caller asked for, when they named one. `nil`
      # and zero disable the check that replies honour it.
      getter declared : Int32?

      def initialize(
        @completion : Crig::Completion::ProviderCapabilities = Crig::Completion::ProviderCapabilities.new,
        @max_documents : Int32 = 0,
        @ndims : Int32 = 0,
        @declared : Int32? = nil,
      )
      end

      # A completion provider's capabilities.
      def self.completion(completion : Crig::Completion::ProviderCapabilities) : self
        new(completion: completion)
      end

      # An embedding model's batch limit and width, with no width declared.
      def self.embedding(max_documents : Int32, ndims : Int32) : self
        new(max_documents: max_documents, ndims: ndims)
      end

      # A reranking model's batch limit.
      def self.rerank(max_documents : Int32) : self
        embedding(max_documents, 0)
      end

      # Record the width the caller named, when they named one.
      def declaring(declared : Int32?) : self
        Capabilities.new(@completion, @max_documents, @ndims, declared)
      end

      # Raises `Crig::ProviderError.mismatched_dimensions` for the first width
      # differing from a positive caller declaration (upstream
      # `ProviderError::MismatchedDimensions`). Otherwise succeeds.
      def honour_declaration(provider : String, widths : Enumerable(Int32)) : Nil
        # Zero is rig's sentinel for an unknown width, never a claim about
        # one: a model absent from every table this build knows resolves to
        # it, and treating that as a declaration would fail every reply.
        requested = @declared
        return if requested.nil? || requested <= 0

        returned = widths.find { |width| width != requested }
        return if returned.nil?

        raise Crig::ProviderError.mismatched_dimensions(provider, requested, returned)
      end
    end
  end
end
