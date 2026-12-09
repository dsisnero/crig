module Crig
  module VectorStore
    # One ranked hit: the best score a document reached, its id and the stored
    # document. The ranking key is the score and the id — the payload never
    # takes part, so a document needs no equality of its own (upstream's
    # `RankingItem`).
    struct SearchResult(D)
      include Comparable(SearchResult(D))

      getter score : Float64
      getter id : String
      getter document : D

      def initialize(@score : Float64, @id : String, @document : D)
      end

      # Ascending score, then descending id: the order the bounded scan evicts
      # the worst hit in (upstream `RankingItem::cmp`).
      def <=>(other : self) : Int32
        # A NaN score is a tie here; the store never ranks one, since a
        # non-finite similarity is filtered before it becomes a hit.
        comparison = (score <=> other.score) || 0
        comparison.zero? ? other.id <=> id : comparison
      end

      def ==(other : self) : Bool
        score == other.score && id == other.id
      end

      def hash(hasher)
        score.hash(hasher)
        id.hash(hasher)
      end
    end

    # Inserting precomputed embeddings into a store (upstream
    # `vector_store::InsertDocuments`, #2561). Every implementation is
    # WASM-compatible for send and sync, as the trait's bounds require.
    module InsertDocuments(D)
      include Crig::WasmCompatSend
      include Crig::WasmCompatSync

      # Insert precomputed embeddings for each document. Callers must supply at
      # least one embedding per document; empty-list behavior is
      # backend-dependent and is not uniformly validated.
      abstract def insert_documents(documents : Enumerable(Tuple(D, Crig::OneOrMany(Crig::Embeddings::Embedding))))
    end

    # Interface for vector store indices
    # Types implementing this interface can be used with Agent.dynamic_context
    module VectorStoreIndex(M, D)
      include Crig::WasmCompatSend
      include Crig::WasmCompatSync

      # The top N most similar documents, most similar first (upstream
      # `VectorStoreIndex::top_n` with the document as JSON).
      abstract def top_n_results(request : Crig::VectorSearchRequest) : Array(VectorSearchResult(JSON::Any))

      # The top N most similar ids, without their documents: a store's id-only
      # search need not read them (upstream `VectorStoreIndex::top_n_ids`,
      # which the retrieval effect serves too).
      abstract def top_n_ids(request : Crig::VectorSearchRequest) : Array(VectorSearchIdResult)
    end

    struct InMemoryVectorIndex(M, D)
      include Crig::ToolDyn
      include VectorStoreIndex(M, D)

      getter model : M
      getter store : InMemoryVectorStore(D)

      def initialize(@model : M, @store : InMemoryVectorStore(D))
      end

      def iter
        @store.iter
      end

      def len : Int32
        @store.len
      end

      def empty? : Bool
        @store.empty?
      end

      def top_n(request : Crig::VectorSearchRequest, type : T.class) : Array(VectorSearchResult(T)) forall T
        prompt_embedding = @model.embed_text(request.query)
        @store.vector_search(prompt_embedding, request.samples.to_i, request.filter, request.threshold).map do |result|
          VectorSearchResult(T).new(result.score, result.id, T.from_json(result.document.to_json))
        end
      end

      def top_n_ids(request : Crig::VectorSearchRequest) : Array(VectorSearchIdResult)
        prompt_embedding = @model.embed_text(request.query)
        @store.vector_search(prompt_embedding, request.samples.to_i, request.filter, request.threshold).map do |result|
          VectorSearchIdResult.new(result.score, result.id)
        end
      end

      def top_n_results(request : Crig::VectorSearchRequest) : Array(VectorSearchResult(JSON::Any))
        prompt_embedding = @model.embed_text(request.query)
        @store.vector_search(prompt_embedding, request.samples.to_i, request.filter, request.threshold).map do |result|
          VectorSearchResult(JSON::Any).new(result.score, result.id, JSON.parse(result.document.to_json))
        end
      end

      def dynamic_top_n(request : Crig::VectorSearchRequest) : Array(VectorSearchResult(JSON::Any))
        top_n_results(request).map do |result|
          VectorSearchResult(JSON::Any).new(
            result.score,
            result.id,
            Crig::VectorStore.prune_document(result.document) || JSON.parse(%({})),
          )
        end
      end

      def dynamic_top_n_ids(request : Crig::VectorSearchRequest) : Array(VectorSearchIdResult)
        top_n_ids(request)
      end

      def name : String
        "search_vector_store"
      end

      def description : String
        "Retrieves the most relevant documents from a vector store based on a query."
      end

      def parameters : JSON::Any
        JSON.parse(%({"type":"object","properties":{"query":{"type":"string","description":"The query string to search for relevant documents in the vector store."},"samples":{"type":"integer","description":"The maxinum number of samples / documents to retrieve.","default":5,"minimum":1},"threshold":{"type":"number","description":"Similarity search threshold. If present, any result with a distance less than this may be omitted from the final result."}},"required":["query","samples"]}))
      end

      # The store as the `search_vector_store` tool (upstream's portable-tool
      # impl): the pruned documents, in rank order.
      def call(request : Crig::VectorSearchRequest) : Array(VectorSearchResult(JSON::Any))
        dynamic_top_n(request)
      end

      def call(args : String) : String
        request = Crig::VectorSearchRequest.from_json(args)
        call(request).to_json
      rescue error : Exception
        raise Crig::ToolError.json_error(error)
      end
    end

    # In-memory vector store with the same builder-oriented workflow as upstream:
    # accumulate documents, choose an index strategy, then build the store.
    struct InMemoryVectorStore(D)
      include InsertDocuments(D)

      getter embeddings : Hash(String, Tuple(D, Crig::OneOrMany(Crig::Embeddings::Embedding)))
      getter index_strategy : IndexStrategy
      getter lsh_index : LSHIndex?
      @lsh_index : LSHIndex?

      def initialize(
        @embeddings : Hash(String, Tuple(D, Crig::OneOrMany(Crig::Embeddings::Embedding))) = {} of String => Tuple(D, Crig::OneOrMany(Crig::Embeddings::Embedding)),
        @index_strategy : IndexStrategy = IndexStrategy.brute_force,
      )
        @lsh_index = nil
        initialize_lsh_index
      end

      # Create a fluent builder for an in-memory vector store.
      def self.builder : InMemoryVectorStoreBuilder(D)
        InMemoryVectorStoreBuilder(D).new
      end

      def self.from_builder(
        embeddings : Hash(String, Tuple(D, Crig::OneOrMany(Crig::Embeddings::Embedding))),
        index_strategy : IndexStrategy,
      ) : self
        new(embeddings, index_strategy)
      end

      def self.from_documents(documents : Enumerable(Tuple(D, Crig::OneOrMany(Crig::Embeddings::Embedding)))) : self
        builder.documents(documents).build
      end

      def self.from_documents_with_ids(
        documents : Enumerable(Tuple(String, D, Crig::OneOrMany(Crig::Embeddings::Embedding))),
      ) : self
        builder.documents_with_ids(documents).build
      end

      def self.from_documents_with_id_f(
        documents : Enumerable(Tuple(D, Crig::OneOrMany(Crig::Embeddings::Embedding))),
        & : D -> String
      ) : self
        builder.documents_with_id_f(documents) { |document| yield document }.build
      end

      def add_documents(documents : Enumerable(Tuple(D, Crig::OneOrMany(Crig::Embeddings::Embedding)))) : self
        index = @embeddings.size
        documents.each do |document, embeddings|
          id = "doc#{index}"
          while @embeddings.has_key?(id)
            index += 1
            id = "doc#{index}"
          end
          @embeddings[id] = {document, embeddings}
          update_lsh_index(id, embeddings)
          index += 1
        end
        self
      end

      def insert_documents(documents : Enumerable(Tuple(D, Crig::OneOrMany(Crig::Embeddings::Embedding)))) : self
        add_documents(documents)
      end

      def add_documents_with_ids(documents : Enumerable(Tuple(String, D, Crig::OneOrMany(Crig::Embeddings::Embedding)))) : self
        documents.each do |id, document, embeddings|
          @embeddings[id] = {document, embeddings}
          update_lsh_index(id, embeddings)
        end
        self
      end

      def add_documents_with_id_f(
        documents : Enumerable(Tuple(D, Crig::OneOrMany(Crig::Embeddings::Embedding))),
        & : D -> String
      ) : self
        documents.each do |document, embeddings|
          id = yield document
          @embeddings[id] = {document, embeddings}
          update_lsh_index(id, embeddings)
        end
        self
      end

      def vector_search(
        prompt_embedding : Crig::Embeddings::Embedding,
        n : Int,
        filter : Crig::VectorStore::Filter(JSON::Any)? = nil,
        threshold : Float64? = nil,
      ) : Array(SearchResult(D))
        case @index_strategy.kind
        when IndexStrategy::Kind::BruteForce
          vector_search_brute_force(prompt_embedding, n, filter, threshold)
        when IndexStrategy::Kind::LSH
          vector_search_lsh(prompt_embedding, n, filter, threshold)
        else
          vector_search_brute_force(prompt_embedding, n, filter, threshold)
        end
      end

      private def sort_ranked(results : Array(SearchResult(D))) : Array(SearchResult(D))
        # Descending score, then ascending id for ties: retrieval stays
        # independent of the underlying hash/pivot iteration order.
        results.sort_by! { |result| {-result.score, result.id} }
      end

      private def vector_search_brute_force(
        prompt_embedding : Crig::Embeddings::Embedding,
        n : Int,
        filter : Crig::VectorStore::Filter(JSON::Any)?,
        threshold : Float64?,
      ) : Array(SearchResult(D))
        results = ranked_results(@embeddings.each, prompt_embedding, filter, threshold)
        sort_ranked(results).first(n)
      end

      private def vector_search_lsh(
        prompt_embedding : Crig::Embeddings::Embedding,
        n : Int,
        filter : Crig::VectorStore::Filter(JSON::Any)?,
        threshold : Float64?,
      ) : Array(SearchResult(D))
        index = @lsh_index
        return vector_search_brute_force(prompt_embedding, n, filter, threshold) unless index

        candidate_ids = index.query(prompt_embedding.vec)
        candidates = candidate_ids.compact_map do |candidate_id|
          entry = @embeddings[candidate_id]?
          entry ? {candidate_id, entry} : nil
        end

        results = ranked_results(candidates.each, prompt_embedding, filter, threshold)
        sort_ranked(results).first(n)
      end

      private def ranked_results(
        entries,
        prompt_embedding : Crig::Embeddings::Embedding,
        filter : Crig::VectorStore::Filter(JSON::Any)?,
        threshold : Float64?,
      ) : Array(SearchResult(D))
        entries.compact_map do |id, (document, embeddings)|
          if filter
            next unless filter.satisfies(JSON.parse(document.to_json))
          end

          # The best finite score across the document's embeddings; NaN cannot
          # outrank a valid one or slip past the threshold.
          best_score = nil.as(Float64?)
          embeddings.each do |embedding|
            score = embedding.cosine_similarity(prompt_embedding, false)
            next unless score.finite?
            next if best_score && score <= best_score

            best_score = score
          end
          best_score || next
          next if threshold && best_score < threshold

          SearchResult(D).new(best_score, id, document)
        end.to_a
      end

      def get_document(id : String, type : T.class) : T? forall T
        entry = @embeddings[id]?
        entry ? T.from_json(entry[0].to_json) : nil
      end

      def index(model : M) : InMemoryVectorIndex(M, D) forall M
        InMemoryVectorIndex(M, D).new(model, self)
      end

      def iter
        @embeddings.each
      end

      def len : Int32
        @embeddings.size.to_i32
      end

      def empty? : Bool
        @embeddings.empty?
      end

      private def initialize_lsh_index : Nil
        return unless @index_strategy.lsh?

        num_tables = @index_strategy.num_tables
        num_hyperplanes = @index_strategy.num_hyperplanes
        return unless num_tables && num_hyperplanes

        first_entry = @embeddings.values.first?
        return unless first_entry
        first_embedding = first_entry[1].first

        index = LSHIndex.new(first_embedding.vec.size, num_tables, num_hyperplanes)
        @embeddings.each do |id, (_, embeddings)|
          update_lsh_index(id, embeddings, index)
        end
        @lsh_index = index
      end

      private def update_lsh_index(
        id : String,
        embeddings : Crig::OneOrMany(Crig::Embeddings::Embedding),
        index : LSHIndex? = @lsh_index,
      ) : Nil
        return unless index

        embeddings.each do |embedding|
          index.insert(id, embedding.vec)
        end
      end
    end
  end
end
