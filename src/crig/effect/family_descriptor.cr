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

      # The variant's tag on the wire (upstream's
      # `#[serde(tag = "family", rename_all = "snake_case")]`).
      def to_wire : String
        case @kind
        in .completion? then "completion"
        in .tool?       then "tool"
        in .embed?      then "embed"
        in .rerank?     then "rerank"
        in .memory?     then "memory"
        in .retrieve?   then "retrieve"
        in .custom?     then "custom"
        end
      end

      # The descriptor's wire form: the tag beside the variant's fields, written
      # in declaration order. Two fields are omitted when absent — a tool's
      # `embedding` and an embedding model's `dims` — and the families that carry
      # no metadata write none.
      def to_json(json : JSON::Builder) : Nil
        json.object do
          json.field "family", to_wire
          write_family_fields(json)
        end
      end

      private def write_family_fields(json : JSON::Builder) : Nil
        case @kind
        in .completion?         then write_completion(json)
        in .tool?               then write_tool(json)
        in .embed?              then write_embed(json)
        in .rerank?             then write_rerank(json)
        in .memory?, .retrieve? then nil # The family is the whole descriptor.
        in .custom?             then write_custom(json)
        end
      end

      private def write_completion(json : JSON::Builder) : Nil
        if model = @model_ref
          json.field "model", model
        end
        if capabilities = @capabilities
          json.field "capabilities" { capabilities.to_json(json) }
        end
      end

      private def write_tool(json : JSON::Builder) : Nil
        if name = @name
          json.field "name", name
        end
        if description = @description
          json.field "description", description
        end
        if parameters = @parameters
          json.field "parameters" { parameters.to_json(json) }
        end
        if embedding = @embedding
          json.field "embedding" { embedding.to_json(json) }
        end
      end

      private def write_embed(json : JSON::Builder) : Nil
        if model = @model
          json.field "model", model
        end
        if dims = @dims
          json.field "dims", dims
        end
        if max_documents = @max_documents
          json.field "max_documents", max_documents
        end
        if modality = @modality
          json.field "modality" { modality.to_json(json) }
        end
      end

      private def write_rerank(json : JSON::Builder) : Nil
        if model = @model
          json.field "model", model
        end
        if max_documents = @max_documents
          json.field "max_documents", max_documents
        end
      end

      private def write_custom(json : JSON::Builder) : Nil
        if kind = @custom_kind
          json.field "kind", kind
        end
      end

      # A read-back requires the fields its variant declares — a completion
      # without its model, or a tool without its schema, is not a descriptor this
      # build wrote — and takes the two omitted ones as absent.
      def self.new(pull : JSON::PullParser) : self
        value = JSON::Any.new(pull).as_h
        tag = value["family"]?.try(&.as_s?)
        raise "A family descriptor requires its family tag" if tag.nil?

        case tag
        when "completion"
          new(
            Kind::Completion,
            model_ref: Crig::Completion::ModelRef.new(required_string(value, "model")),
            capabilities: Crig::Completion::ProviderCapabilities.from_json(required(value, "capabilities").to_json),
          )
        when "tool"
          new(
            Kind::Tool,
            name: required_string(value, "name"),
            description: required_string(value, "description"),
            parameters: required(value, "parameters"),
            embedding: value["embedding"]?.try { |entry| ToolEmbeddingDescriptor.from_json(entry.to_json) },
          )
        when "embed"
          modality = value["modality"]?
          raise Crig::ProviderError.response("A family descriptor requires modality") if modality.nil?

          new(
            Kind::Embed,
            model: required_string(value, "model"),
            dims: value["dims"]?.try(&.as_i?),
            max_documents: required(value, "max_documents").as_i?,
            modality: EmbedModality.from_json(modality.to_json),
          )
        when "rerank"
          new(
            Kind::Rerank,
            model: required_string(value, "model"),
            max_documents: required(value, "max_documents").as_i?,
          )
        when "memory"   then memory
        when "retrieve" then retrieve
        when "custom"   then new(Kind::Custom, custom_kind: required_string(value, "kind"))
        else
          raise JSON::ParseException.new("Unknown family: #{tag.inspect}", 0, 0)
        end
      end

      private def self.required(value : Hash(String, JSON::Any), key : String) : JSON::Any
        required = value[key]?
        raise Crig::ProviderError.response("A family descriptor requires #{key}") if required.nil?

        required
      end

      private def self.required_string(value : Hash(String, JSON::Any), key : String) : String
        required(value, key).as_s? || raise Crig::ProviderError.response("A family descriptor requires #{key} as a string")
      end
    end
  end
end
