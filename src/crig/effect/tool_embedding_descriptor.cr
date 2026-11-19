module Crig
  module Effect
    # The embedding context of a retrievable tool: what a tool advertises for
    # retrieval, as data (upstream `effect::ToolEmbeddingDescriptor`, #2538).
    struct ToolEmbeddingDescriptor
      # The tool's serialized context.
      getter context : JSON::Any
      # The documents the tool is retrieved by.
      getter embedding_docs : Array(String)

      def initialize(@context : JSON::Any, @embedding_docs : Array(String))
      end

      def to_json(json : JSON::Builder) : Nil
        json.object do
          json.field "context" { @context.to_json(json) }
          json.field "embedding_docs" do
            json.array { @embedding_docs.each { |doc| json.string(doc) } }
          end
        end
      end

      def self.new(pull : JSON::PullParser) : self
        value = JSON::Any.new(pull).as_h
        context = value["context"]? || raise "ToolEmbeddingDescriptor requires context"
        docs = value["embedding_docs"]?.try(&.as_a?) || raise "ToolEmbeddingDescriptor requires embedding_docs"
        new(context, docs.map(&.as_s))
      end
    end
  end
end
