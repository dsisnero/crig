require "../completion/request"
require "./effect_family"
require "./embed_inputs"
require "./rerank_request"
require "./memory_op"
require "./retrieve_query"

module Crig
  module Effect
    # One effect: what a handler is asked to do (upstream `effect::EffectKind`,
    # #2538). Tagged `effect` with a named field per variant.
    #
    # Each kind answers three questions: the family it belongs to, the label it is
    # classified under — a custom effect's own label, every other kind its
    # family's — and whether it answers as a stream, which only a streaming
    # completion does.
    struct EffectKind
      enum Kind
        # A completion request.
        Completion
        # A tool call. The context the tool runs with is not on the wire.
        ToolCall
        # An embedding request.
        Embed
        # A reranking request.
        Rerank
        # A conversation-memory operation.
        Memory
        # A retrieval.
        Retrieve
        # An out-of-tree effect.
        Custom
      end

      getter kind : Kind
      # `Completion`: the prepared request.
      getter request : Crig::Completion::Request::CompletionRequest?
      # `Completion`: whether the answer streams, rather than being unary.
      getter? stream : Bool
      # `ToolCall`: the tool's name.
      getter tool_name : String?
      # `ToolCall`: the raw JSON arguments, as the model produced them.
      getter args : String?
      # `Embed`: the inputs to embed.
      getter inputs : EmbedInputs?
      # `Rerank`: the query and the documents.
      getter rerank_request : RerankRequest?
      # `Memory`: the operation.
      getter op : MemoryOp?
      # `Retrieve`: the query.
      getter query : RetrieveQuery?
      # `Custom`: the host-defined kind label.
      getter custom_kind : String?
      # `Custom`: the host-defined payload.
      getter payload : JSON::Any?

      def initialize(
        @kind : Kind,
        @request : Crig::Completion::Request::CompletionRequest? = nil,
        @stream : Bool = false,
        @tool_name : String? = nil,
        @args : String? = nil,
        @inputs : EmbedInputs? = nil,
        @rerank_request : RerankRequest? = nil,
        @op : MemoryOp? = nil,
        @query : RetrieveQuery? = nil,
        @custom_kind : String? = nil,
        @payload : JSON::Any? = nil,
      )
      end

      # A completion request, unary unless `stream` says otherwise.
      def self.completion(request : Crig::Completion::Request::CompletionRequest, stream : Bool) : self
        new(Kind::Completion, request: request, stream: stream)
      end

      # A tool call with the raw JSON arguments the model produced.
      def self.tool_call(name : String, args : String) : self
        new(Kind::ToolCall, tool_name: name, args: args)
      end

      # An embedding request.
      def self.embed(inputs : EmbedInputs) : self
        new(Kind::Embed, inputs: inputs)
      end

      # A reranking request.
      def self.rerank(request : RerankRequest) : self
        new(Kind::Rerank, rerank_request: request)
      end

      # A conversation-memory operation.
      def self.memory(op : MemoryOp) : self
        new(Kind::Memory, op: op)
      end

      # A retrieval.
      def self.retrieve(query : RetrieveQuery) : self
        new(Kind::Retrieve, query: query)
      end

      # An out-of-tree effect with its host-defined label.
      def self.custom(kind : String, payload : JSON::Any) : self
        new(Kind::Custom, custom_kind: kind, payload: payload)
      end

      # The family this effect belongs to (upstream `EffectKind::family`).
      def family : EffectFamily
        case @kind
        in .completion? then EffectFamily::Completion
        in .tool_call?  then EffectFamily::Tool
        in .embed?      then EffectFamily::Embed
        in .rerank?     then EffectFamily::Rerank
        in .memory?     then EffectFamily::Memory
        in .retrieve?   then EffectFamily::Retrieve
        in .custom?     then EffectFamily::Custom
        end
      end

      # The classification label without payload data: a custom effect's own
      # label, every other kind its family's (upstream `EffectKind::name`).
      def name : String
        case @kind
        in .custom? then @custom_kind || raise "A custom effect carries its label"
        in .completion?, .tool_call?, .embed?, .rerank?, .memory?, .retrieve?
          family.name
        end
      end

      # Whether this effect answers as a stream. Only a streaming completion
      # does; every other kind is unary (upstream `EffectKind::streams`).
      def streams? : Bool
        @kind.completion? && @stream
      end

      # The variant's tag on the wire (upstream's
      # `#[serde(tag = "effect", rename_all = "snake_case")]`).
      def to_wire : String
        case @kind
        in .completion? then "completion"
        in .tool_call?  then "tool_call"
        in .embed?      then "embed"
        in .rerank?     then "rerank"
        in .memory?     then "memory"
        in .retrieve?   then "retrieve"
        in .custom?     then "custom"
        end
      end

      def to_json(json : JSON::Builder) : Nil
        json.object do
          json.field "effect", to_wire
          case @kind
          in .completion?
            if request = @request
              json.field "request" { request.to_json(json) }
            end
            json.field "stream", @stream
          in .tool_call?
            if name = @tool_name
              json.field "name", name
            end
            if arguments = @args
              json.field "args", arguments
            end
          in .embed?
            if inputs = @inputs
              json.field "inputs" { inputs.to_json(json) }
            end
          in .rerank?
            if request = @rerank_request
              json.field "request" { request.to_json(json) }
            end
          in .memory?
            if op = @op
              json.field "op" { op.to_json(json) }
            end
          in .retrieve?
            if query = @query
              json.field "query" { query.to_json(json) }
            end
          in .custom?
            if kind = @custom_kind
              json.field "kind", kind
            end
            if payload = @payload
              json.field "payload" { payload.to_json(json) }
            end
          end
        end
      end

      # A read-back requires every field the variant declares, as upstream's
      # derived serde does — a completion without its `stream` flag, or a tool
      # call without its arguments, is not an effect this build wrote.
      def self.new(pull : JSON::PullParser) : self
        value = JSON::Any.new(pull).as_h
        tag = value["effect"]?.try(&.as_s?)
        raise "An effect requires its effect tag" if tag.nil?

        case tag
        when "completion"
          new(
            Kind::Completion,
            request: Crig::Completion::Request::CompletionRequest.from_json(required(value, "request").to_json),
            stream: required_flag(value, "stream"),
          )
        when "tool_call"
          new(
            Kind::ToolCall,
            tool_name: required_string(value, "name"),
            args: required_string(value, "args"),
          )
        when "embed"
          new(Kind::Embed, inputs: EmbedInputs.from_json(required(value, "inputs").to_json))
        when "rerank"
          new(Kind::Rerank, rerank_request: RerankRequest.from_json(required(value, "request").to_json))
        when "memory"
          new(Kind::Memory, op: MemoryOp.from_json(required(value, "op").to_json))
        when "retrieve"
          new(Kind::Retrieve, query: RetrieveQuery.from_json(required(value, "query").to_json))
        when "custom"
          new(
            Kind::Custom,
            custom_kind: required_string(value, "kind"),
            payload: required(value, "payload"),
          )
        else
          raise JSON::ParseException.new("Unknown effect: #{tag.inspect}", 0, 0)
        end
      end

      private def self.required(value : Hash(String, JSON::Any), key : String) : JSON::Any
        required = value[key]?
        raise Crig::ProviderError.response("An effect requires #{key}") if required.nil?

        required
      end

      private def self.required_string(value : Hash(String, JSON::Any), key : String) : String
        required(value, key).as_s? || raise Crig::ProviderError.response("An effect requires #{key} as a string")
      end

      # A `false` is a value here, not an absence: bind it before judging it.
      private def self.required_flag(value : Hash(String, JSON::Any), key : String) : Bool
        flag = required(value, key).as_bool?
        raise Crig::ProviderError.response("An effect requires #{key} as a flag") if flag.nil?

        flag.as(Bool)
      end
    end
  end
end
