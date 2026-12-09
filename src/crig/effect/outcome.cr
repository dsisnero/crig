require "../completion/completion_response"
require "../completion/stored_object"
require "../rerank"
require "./effect_family"
require "./embed_outputs"
require "./memory_outcome"
require "./retrieved_documents"
require "../tool/result"

module Crig
  module Effect
    # What a handler answered (upstream `effect::Outcome`, #2538).
    #
    # A tagged Rust enum becomes a kind-tagged struct here, and `#completion`
    # holds the **erased** completion response: the port's generic
    # `CompletionResponse(T)` at `T = JSON::Any`, which is upstream's
    # non-generic shape (its `raw` is the provider document as JSON). A typed
    # response crosses the bus through `CompletionResponse#erased`.
    struct Outcome
      enum Kind
        # A unary completion.
        Completion
        # A tool call's result. The values a tool published into its context are
        # not on the wire.
        ToolResult
        # Embeddings.
        Embeddings
        # A reranking.
        Reranked
        # A memory operation's answer.
        Memory
        # Retrieved documents.
        Documents
        # An out-of-tree answer.
        Custom
      end

      getter kind : Kind
      getter completion : Crig::Completion::CompletionResponse(JSON::Any)?
      getter tool_result : Crig::Tool::ToolResult?
      getter embeddings : EmbedOutputs?
      getter reranked : Crig::RerankResponse?
      getter memory : MemoryOutcome?
      getter documents : RetrievedDocuments?
      getter custom : JSON::Any?

      def initialize(
        @kind : Kind,
        @completion : Crig::Completion::CompletionResponse(JSON::Any)? = nil,
        @tool_result : Crig::Tool::ToolResult? = nil,
        @embeddings : EmbedOutputs? = nil,
        @reranked : Crig::RerankResponse? = nil,
        @memory : MemoryOutcome? = nil,
        @documents : RetrievedDocuments? = nil,
        @custom : JSON::Any? = nil,
      )
      end

      # A unary completion. A typed response is erased on the way in.
      def self.completion(response : Crig::Completion::CompletionResponse) : self
        new(Kind::Completion, completion: response.erased)
      end

      # A tool call's result.
      def self.tool_result(result : Crig::Tool::ToolResult) : self
        new(Kind::ToolResult, tool_result: result)
      end

      # Embeddings.
      def self.embeddings(outputs : EmbedOutputs) : self
        new(Kind::Embeddings, embeddings: outputs)
      end

      # A reranking.
      def self.reranked(response : Crig::RerankResponse) : self
        new(Kind::Reranked, reranked: response)
      end

      # A memory operation's answer.
      def self.memory(outcome : MemoryOutcome) : self
        new(Kind::Memory, memory: outcome)
      end

      # Retrieved documents.
      def self.documents(documents : RetrievedDocuments) : self
        new(Kind::Documents, documents: documents)
      end

      # An out-of-tree answer, nested so every JSON shape is representable.
      def self.custom(payload : JSON::Any) : self
        new(Kind::Custom, custom: payload)
      end

      # The family this answer belongs to (upstream `Outcome::family`).
      def family : EffectFamily
        case @kind
        in .completion?  then EffectFamily::Completion
        in .tool_result? then EffectFamily::Tool
        in .embeddings?  then EffectFamily::Embed
        in .reranked?    then EffectFamily::Rerank
        in .memory?      then EffectFamily::Memory
        in .documents?   then EffectFamily::Retrieve
        in .custom?      then EffectFamily::Custom
        end
      end

      # The variant's tag on the wire (upstream's
      # `#[serde(tag = "outcome", rename_all = "snake_case")]`).
      def to_wire : String
        case @kind
        in .completion?  then "completion"
        in .tool_result? then "tool_result"
        in .embeddings?  then "embeddings"
        in .reranked?    then "reranked"
        in .memory?      then "memory"
        in .documents?   then "documents"
        in .custom?      then "custom"
        end
      end

      # The answer's wire form. Upstream's tag carries no `content`, so a
      # newtype variant's payload is a map that the tag joins — its fields are
      # written *beside* the tag, not under a wrapper — while a struct variant
      # (`ToolResult`, `Custom`) nests its payload under the declared field name.
      def to_json(json : JSON::Builder) : Nil
        json.object do
          json.field "outcome", to_wire
          case @kind
          in .completion?
            completion.try(&.write_fields(json))
          in .tool_result?
            if result = @tool_result
              json.field "result" { result.to_json(json) }
            end
          in .embeddings?
            embeddings.try(&.write_fields(json))
          in .reranked?
            reranked.try(&.write_fields(json))
          in .memory?
            memory.try(&.write_fields(json))
          in .documents?
            documents.try(&.write_fields(json))
          in .custom?
            if payload = @custom
              json.field "payload" { payload.to_json(json) }
            end
          end
        end
      end

      # The tag names the variant; every other field is that variant's own
      # document. Both are read as their original tokens (`StoredObject`), so a
      # nested history keeps its exact offsets instead of passing through
      # `JSON::Any`'s signed slot.
      def self.new(pull : JSON::PullParser) : self
        object = Crig::Completion::StoredObject.new(pull)
        tag = object.string?("outcome")
        raise JSON::ParseException.new("An outcome requires its outcome tag", 0, 0) if tag.nil?

        kind = kind_for_wire(tag)
        # A flattened variant's own document: the payload's fields, which the tag
        # that named the variant is the only thing missing from.
        document = object.without("outcome")
        case kind
        in .tool_result?
          result = object.raw("result")
          raise JSON::ParseException.new("A tool result outcome carries its result", 0, 0) if result.nil?

          new(kind, tool_result: Crig::Tool::ToolResult.from_json(result))
        in .custom?
          payload = object.raw("payload")
          raise JSON::ParseException.new("A custom outcome carries its payload", 0, 0) if payload.nil?

          new(kind, custom: JSON.parse(payload))
        in .completion?
          new(kind, completion: Crig::Completion.erased_response(document))
        in .embeddings?
          new(kind, embeddings: EmbedOutputs.from_json(document))
        in .reranked?
          new(kind, reranked: Crig::RerankResponse.from_json(document))
        in .memory?
          new(kind, memory: MemoryOutcome.from_json(document))
        in .documents?
          new(kind, documents: RetrievedDocuments.from_json(document))
        end
      end

      private def self.kind_for_wire(tag : String) : Kind
        case tag
        when "completion"  then Kind::Completion
        when "tool_result" then Kind::ToolResult
        when "embeddings"  then Kind::Embeddings
        when "reranked"    then Kind::Reranked
        when "memory"      then Kind::Memory
        when "documents"   then Kind::Documents
        when "custom"      then Kind::Custom
        else
          raise JSON::ParseException.new("Unknown outcome: #{tag.inspect}", 0, 0)
        end
      end
    end
  end
end
