module Crig
  module Effect
    # A reranking request (upstream `effect::RerankRequest`, #2538): the query
    # and the documents a rerank model's call orders.
    struct RerankRequest
      getter query : String
      # The documents, in input order.
      getter documents : Array(String)

      def initialize(@query : String, @documents : Array(String))
      end

      def to_json(json : JSON::Builder) : Nil
        json.object do
          json.field "query", @query
          json.field "documents" { json.array { @documents.each { |document| json.string(document) } } }
        end
      end

      def self.new(pull : JSON::PullParser) : self
        value = JSON::Any.new(pull).as_h
        query = value["query"]?.try(&.as_s?)
        raise "A rerank request requires its query" if query.nil?

        documents = value["documents"]?.try(&.as_a?)
        raise "A rerank request requires its documents" if documents.nil?

        new(query, documents.map do |document|
          document.as_s? || raise "A rerank document must be a string"
        end)
      end
    end
  end
end
