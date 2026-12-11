require "./response_metadata"
require "./response_identity"
require "json"
require "http/headers"

module Crig
  module Completion
    struct CompletionResponse(T)
      getter choice : Array(AssistantContent)
      getter usage : Usage
      getter raw_response : T
      getter response_id : String?
      getter provider_request_id : String?
      getter provider : String
      getter model : String?
      getter finish_reason : FinishReason?
      getter response_headers : HTTP::Headers?
      getter raw_body : String?
      getter normalized_raw : JSON::Any?
      # The API of the route that answered (`Wire::Descriptor#api`): what a
      # reply's typed extras are read against. The route states none for a
      # transport that carries no typed options.
      getter api : String?
      getter origin : Origin

      # The provider descriptor name (upstream `CompletionResponse::provider`):
      # the origin's provider, so a caller reads it without reaching through.
      def provider : String
        @origin.provider
      end

      # The model the provider reported, when it reported one (upstream
      # `CompletionResponse::model`).
      def model : String?
        @origin.response_model
      end

      # The provider's response id, when it sent one (upstream
      # `CompletionResponse::response_id`).
      def response_id : String?
        @origin.response_id
      end

      property error : String?
      property aborted : String?
      property? accepts_unknown_finish_reasons : Bool

      def initialize(
        @choice : Array(AssistantContent),
        @usage : Usage,
        @raw_response : T,
        @response_id : String? = nil,
        @model : String? = nil,
        @finish_reason : FinishReason? = nil,
        @provider_request_id : String? = nil,
        @provider : String = "unknown",
        @response_headers : HTTP::Headers? = nil,
        @raw_body : String? = nil,
        @normalized_raw : JSON::Any? = nil,
        @api : String? = nil,
        origin : Origin? = nil,
        @error : String? = nil,
        @aborted : String? = nil,
        @accepts_unknown_finish_reasons : Bool = false,
      )
        @origin = origin || Origin.new(@api || @provider, @provider, @model || "")
        # `Origin` is a struct: test it by name, never `if origin`
        # (`plans/parity/reference/porting-gotchas.md`).
        given = origin
        if given.nil?
          @origin.response_model = @model
          @origin.response_id = @response_id
        else
          @provider = given.provider
          @model = given.response_model
          @response_id = given.response_id
        end
        @api = @origin.api.as_str
        if @finish_reason.try(&.kind.stop?) && @choice.any?(&.kind.tool_call?)
          @finish_reason = FinishReason.new(FinishReason::Kind::ToolCalls)
        end
      end

      # Compatibility constructor for provider adapters that have not yet
      # migrated from the old non-empty wrapper.
      def initialize(
        choice : Crig::OneOrMany(AssistantContent),
        usage : Usage,
        raw_response : T,
        response_id : String? = nil,
        model : String? = nil,
        finish_reason : FinishReason? = nil,
        provider_request_id : String? = nil,
        provider : String = "unknown",
        response_headers : HTTP::Headers? = nil,
        raw_body : String? = nil,
        normalized_raw : JSON::Any? = nil,
        api : String? = nil,
        origin : Origin? = nil,
        error : String? = nil,
        aborted : String? = nil,
        accepts_unknown_finish_reasons : Bool = false,
      )
        initialize(choice.to_a, usage, raw_response, response_id, model, finish_reason, provider_request_id, provider, response_headers, raw_body, normalized_raw, api, origin, error, aborted, accepts_unknown_finish_reasons)
      end

      def identity : ResponseIdentity
        ResponseIdentity.new(@response_id, @provider_request_id)
      end

      # The text parts of [`#choice`], concatenated in order (upstream
      # `CompletionResponse::text`).
      def text : String
        @choice.compact_map { |part| part.text.try(&.text) if part.kind.text? }.join
      end

      # The reasoning text and summaries of [`#choice`], concatenated in order
      # (upstream `CompletionResponse::reasoning`). Encrypted and redacted
      # reasoning carries no text, so a sealed thought contributes nothing.
      def reasoning : String
        @choice.compact_map do |part|
          Crig::Completion.reasoning_text(part.reasoning) if part.kind.reasoning?
        end.join
      end

      # The tool calls in [`#choice`], in order (upstream
      # `CompletionResponse::tool_calls`).
      def tool_calls : Array(Crig::Completion::ToolCall)
        @choice.compact_map { |part| part.tool_call if part.kind.tool_call? }
      end

      # The stop and origin are fold-owned; a runtime reads this one verdict.
      def stop : StopReason
        if error = @error
          return StopReason.error(error)
        end
        if reason = @aborted
          return StopReason.aborted(reason)
        end
        finish = @finish_reason
        unless finish.nil?
          case finish.kind
          in .length?         then return StopReason.length
          in .tool_calls?     then return StopReason.tool_use
          in .content_filter? then return StopReason.error("Provider finish_reason: content_filter")
          in .other?
            return StopReason.error("Provider finish_reason: #{finish.other}") unless @accepts_unknown_finish_reasons
          in .stop?
          end
        end
        tool_calls.empty? ? StopReason.stop : StopReason.tool_use
      end

      def accept_unknown_finish_reasons(accept : Bool) : self
        response = self
        response.accepts_unknown_finish_reasons = accept
        response
      end

      def head : AssistantMessage
        AssistantMessage.new(origin: @origin, stop: stop)
      end

      def continued(content : Array(AssistantContent)) : AssistantMessage
        kept = content.map { |block| @choice.includes?(block) ? block : block.canonical }
        AssistantMessage.rolled_back(@origin, kept)
      end

      def message : Crig::Completion::Message?
        return if @choice.empty?
        Crig::Completion::Message.assistant(head.with_content(@choice))
      end

      def metadata : ResponseMetadata
        ResponseMetadata.new(@provider, wire_raw, identity, @usage, @model, @finish_reason, @response_headers, @raw_body, erased)
      end

      # The provider's own document as JSON (upstream `CompletionResponse::raw`).
      def raw : JSON::Any
        wire_raw
      end

      # `reader`'s typed view of the reply's document — nil unless `provider`
      # produced the reply (upstream `CompletionResponse::extras`, which is
      # generic over the marker; Crystal has no associated types, so the caller
      # names the marker's `PROVIDER` and its extras type, whose own
      # `from_reply(api, raw)` is the read the conformance walk already
      # exercises). A document that holds nothing reads nil; a document of
      # another shape raises the extras' own decode error, as upstream's
      # `Err(serde_json::Error)` does.
      def extras(provider : String, reader : T.class) : T? forall T
        return unless @provider == provider

        document = wire_raw
        return if document.raw.nil?

        reader.from_reply(@api || "", document)
      end

      # The upstream `extras_lossy`: the typed view, or the empty one when it
      # cannot be read (another provider produced the reply, or the document
      # does not hold it). A decode failure reads empty too, which upstream logs
      # at debug; `#extras` is the door that tells the cases apart.
      def extras_lossy(provider : String, reader : T.class) : T forall T
        extras(provider, reader) || reader.new
      rescue JSON::ParseException
        reader.new
      end

      # The provider's own document as JSON: what was normalized for the wire
      # when a transport supplied it, else a raw payload that already is JSON,
      # else its rendering (a `JSON::Serializable` payload renders as its JSON
      # document). This is the one rule `#metadata` and the wire form share, so
      # an erased response and its metadata never disagree.
      private def wire_raw : JSON::Any
        normalized = @normalized_raw
        unless normalized.nil?
          return normalized
        end

        case response = @raw_response
        when JSON::Any then response
        else                JSON::Any.new(response.to_s)
        end
      end

      # This response erased to the form that crosses a bus: the port's generic
      # type at `T = JSON::Any`, whose raw is JSON (upstream's non-generic
      # `CompletionResponse` holds a `serde_json::Value`).
      def erased : CompletionResponse(JSON::Any)
        raw = wire_raw
        CompletionResponse(JSON::Any).new(
          @choice,
          @usage,
          raw,
          @response_id,
          @model,
          @finish_reason,
          @provider_request_id,
          @provider,
          @response_headers,
          @raw_body,
          raw,
          @api,
          @origin,
          @error,
          @aborted,
          @accepts_unknown_finish_reasons,
        )
      end

      # The wire form (upstream's derived `Serialize`): the choice, the usage,
      # the three identifiers, the finish reason, the provider, the model and
      # the raw document. Only `provider_request_id` is dropped when absent, so
      # a reader always finds the others — as null where they are. The
      # transport's headers and raw body are not upstream fields and stay off
      # the wire.
      def write_fields(json : JSON::Builder) : Nil
        json.field "choice" do
          json.array { @choice.each(&.to_json(json)) }
        end
        json.field "usage" { @usage.to_json(json) }
        if provider_request_id = @provider_request_id
          json.field "provider_request_id", provider_request_id
        end
        json.field "finish_reason" do
          reason = @finish_reason
          if reason.nil?
            json.null
          else
            reason.to_json(json)
          end
        end
        json.field "origin", @origin
        json.field "error", @error if @error
        json.field "aborted", @aborted if @aborted
        json.field "accepts_unknown_finish_reasons", true if @accepts_unknown_finish_reasons
        json.field "raw" { wire_raw.to_json(json) }
      end

      def to_json(json : JSON::Builder) : Nil
        json.object { write_fields(json) }
      end

      def with_transport_metadata(headers : HTTP::Headers, raw_body : String, normalized_raw : JSON::Any? = nil) : self
        request_id = headers["x-request-id"]? || headers["request-id"]? || @provider_request_id
        self.class.new(
          @choice,
          @usage,
          @raw_response,
          @response_id,
          @model,
          @finish_reason,
          request_id,
          @provider,
          headers,
          raw_body,
          normalized_raw || @normalized_raw,
          @api,
          @origin,
          @error,
          @aborted,
          @accepts_unknown_finish_reasons,
        )
      end
    end

    # An empty identifier the provider sent is no identifier (upstream
    # `provider_response::reported`).
    private def self.reported(id : String?) : String?
      id.try { |value| value.empty? ? nil : value }
    end

    # A completion response read back off the wire into the erased form
    # (upstream's `CompletionResponseRepr` → `CompletionResponse`): the finish
    # reason reconciles with the choice and an empty identifier is no
    # identifier. The document's fields are read as their own tokens
    # (`StoredObject`), so a stored history inside the choice keeps its exact
    # offsets instead of passing through `JSON::Any`'s signed slot.
    def self.erased_response(document : String) : CompletionResponse(JSON::Any)
      stored = StoredObject.new(JSON::PullParser.new(document))
      choice = stored.required("choice", Array(AssistantContent))
      usage = stored.required("usage", Usage)
      origin = stored.required("origin", Origin)
      origin.response_id = reported(origin.response_id)
      origin.response_model = reported(origin.response_model)
      raw = stored.required("raw", JSON::Any)
      accepts_unknown = stored.raw("accepts_unknown_finish_reasons")

      CompletionResponse(JSON::Any).new(
        choice,
        usage,
        raw,
        nil,
        nil,
        stored.optional("finish_reason", Crig::Completion::FinishReason),
        reported(stored.string?("provider_request_id")),
        origin.provider,
        normalized_raw: raw,
        origin: origin,
        error: stored.string?("error"),
        aborted: stored.string?("aborted"),
        accepts_unknown_finish_reasons: accepts_unknown == "true",
      )
    end

    # The same read for a caller that already holds the document as `JSON::Any`
    # — the form that has already narrowed a value past the signed range.
    def self.erased_response(value : JSON::Any) : CompletionResponse(JSON::Any)
      erased_response(value.to_json)
    end
  end
end
