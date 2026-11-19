require "../completion/model_ref"
require "../completion/provider_capabilities"
require "./embed_modality"
require "./effect_family"
require "./tool_embedding_descriptor"

module Crig
  module Effect
    # The family-keyed description of a handler (upstream
    # `effect::FamilyDescriptor`, #2538): the variant *is* the family, and its
    # payload is the metadata a runtime validates a row against or prepares a
    # request with.
    #
    # A tagged Rust enum becomes a kind-tagged struct here, as it does elsewhere
    # in the port; `#family` reads the kind back.
    struct FamilyDescriptor
      enum Kind
        Completion
        Tool
        Embed
        Rerank
        Memory
        Retrieve
        Custom
      end

      getter kind : Kind
      # `Completion`: the model's label.
      getter model_ref : Crig::Completion::ModelRef?
      # `Completion`: the capability snapshot; `Embed`/`Rerank` reuse it for the
      # batch limit the family advertises.
      getter capabilities : Crig::Completion::ProviderCapabilities?
      # `Tool`: the name the model calls it by, its description and its schema.
      getter name : String?
      getter description : String?
      getter parameters : JSON::Any?
      # `Tool`: present when the tool is retrievable by embedding.
      getter embedding : ToolEmbeddingDescriptor?
      # `Embed`/`Rerank`: the model's label.
      getter model : String?
      # `Embed`: the vector dimension, when the model declares one.
      getter dims : Int32?
      # `Embed`: the largest batch the model accepts.
      getter max_documents : Int32?
      # `Embed`: whether the model embeds text or images.
      getter modality : EmbedModality?
      # `Custom`: the out-of-tree kind label the handler answers.
      getter custom_kind : String?

      def initialize(
        @kind : Kind,
        @model_ref : Crig::Completion::ModelRef? = nil,
        @capabilities : Crig::Completion::ProviderCapabilities? = nil,
        @name : String? = nil,
        @description : String? = nil,
        @parameters : JSON::Any? = nil,
        @embedding : ToolEmbeddingDescriptor? = nil,
        @model : String? = nil,
        @dims : Int32? = nil,
        @max_documents : Int32? = nil,
        @modality : EmbedModality? = nil,
        @custom_kind : String? = nil,
      )
      end

      # A completion model's descriptor.
      def self.completion(
        model : Crig::Completion::ModelRef,
        capabilities : Crig::Completion::ProviderCapabilities,
      ) : self
        new(Kind::Completion, model_ref: model, capabilities: capabilities)
      end

      # A tool's descriptor.
      def self.tool(
        name : String,
        description : String,
        parameters : JSON::Any,
        embedding : ToolEmbeddingDescriptor? = nil,
      ) : self
        new(
          Kind::Tool,
          name: name,
          description: description,
          parameters: parameters,
          embedding: embedding,
        )
      end

      # An embedding model's descriptor.
      def self.embed(
        model : String,
        max_documents : Int32,
        modality : EmbedModality,
        dims : Int32? = nil,
      ) : self
        new(
          Kind::Embed,
          model: model,
          max_documents: max_documents,
          modality: modality,
          dims: dims,
        )
      end

      # A reranking model's descriptor.
      def self.rerank(model : String, max_documents : Int32) : self
        new(Kind::Rerank, model: model, max_documents: max_documents)
      end

      # A conversation-memory backend's descriptor.
      def self.memory : self
        new(Kind::Memory)
      end

      # A vector-store index's descriptor.
      def self.retrieve : self
        new(Kind::Retrieve)
      end

      # An out-of-tree handler's descriptor, naming the kind it answers.
      def self.custom(kind : String) : self
        new(Kind::Custom, custom_kind: kind)
      end

      # The family this descriptor belongs to.
      def family : EffectFamily
        case @kind
        in .completion? then EffectFamily::Completion
        in .tool?       then EffectFamily::Tool
        in .embed?      then EffectFamily::Embed
        in .rerank?     then EffectFamily::Rerank
        in .memory?     then EffectFamily::Memory
        in .retrieve?   then EffectFamily::Retrieve
        in .custom?     then EffectFamily::Custom
        end
      end
    end
  end
end
