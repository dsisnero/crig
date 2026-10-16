require "../completion/provider_capabilities"

module Crig
  module Wire
    # The provider returned vectors of a width other than the one the caller
    # declared through an embedding wire's `ndims` argument
    # (upstream `ProviderError::MismatchedDimensions`, #2561). Raised only
    # when the width was set explicitly.
    class MismatchedDimensionsError < Exception
      # Provider whose response disagreed with the declared width.
      getter provider : String
      # Width the caller declared.
      getter requested : Int32
      # Width the provider actually returned.
      getter returned : Int32

      def initialize(@provider : String, @requested : Int32, @returned : Int32)
        super(
          "#{@provider} embedding response returned #{@returned}-dimension vectors, but the " \
          "model was created with #{@requested} dimensions; this provider does not resize " \
          "embeddings"
        )
      end
    end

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

      # Raises `MismatchedDimensionsError` for the first width differing from a
      # positive caller declaration. Otherwise succeeds.
      def honour_declaration(provider : String, widths : Enumerable(Int32)) : Nil
        # Zero is rig's sentinel for an unknown width, never a claim about
        # one: a model absent from every table this build knows resolves to
        # it, and treating that as a declaration would fail every reply.
        requested = @declared
        return if requested.nil? || requested <= 0

        returned = widths.find { |width| width != requested }
        return if returned.nil?

        raise MismatchedDimensionsError.new(provider, requested, returned)
      end
    end
  end
end
