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
      getter message_id : String?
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
      property error : String?
      property aborted : String?
      property? accepts_unknown_finish_reasons : Bool

      def initialize(
        @choice : Array(AssistantContent),
        @usage : Usage,
        @raw_response : T,
        @message_id : String? = nil,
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
        if origin
          @provider = origin.provider
          @model = origin.response_model
          @response_id = origin.response_id
        else
          @origin.response_model = @model
          @origin.response_id = @response_id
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
        message_id : String? = nil,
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
        initialize(choice.to_a, usage, raw_response, message_id, response_id, model, finish_reason, provider_request_id, provider, response_headers, raw_body, normalized_raw, api, origin, error, aborted, accepts_unknown_finish_reasons)
      end

      def identity : ResponseIdentity
        ResponseIdentity.new(@message_id, @response_id, @provider_request_id)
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
        if finish = @finish_reason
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
        if normalized = @normalized_raw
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
          @message_id,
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
        json.field "message_id", @message_id
        json.field "response_id", @response_id
        if provider_request_id = @provider_request_id
          json.field "provider_request_id", provider_request_id
        end
        json.field "finish_reason" do
          if reason = @finish_reason
            reason.to_json(json)
          else
            json.null
          end
        end
        json.field "origin", @origin
        json.field "error", @error if @error
        json.field "aborted", @aborted if @aborted
        json.field "accepts_unknown_finish_reasons", true if @accepts_unknown_finish_reasons
        json.field "provider", @provider
        json.field "model", @model
        json.field "raw" { wire_raw.to_json(json) }
        json.field "api", @api unless @api.nil?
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
          @message_id,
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
    # identifier.
    def self.erased_response(value : JSON::Any) : CompletionResponse(JSON::Any)
      object = value.as_h
      choice = (object["choice"]?.try(&.as_a?) || [] of JSON::Any).map do |part|
        Crig::Completion::AssistantContent.from_json(part.to_json)
      end
      usage = object["usage"]?.try { |raw| Crig::Completion::Usage.from_json(raw.to_json) } || Crig::Completion::Usage.new
      origin = object["origin"]?.try { |stored| Origin.from_json(stored.to_json) }
      provider = origin.try(&.provider) || object["provider"]?.try(&.as_s?)
      raise "A completion response requires its provider" if provider.nil?

      raw = object["raw"]?
      raise "A completion response requires its raw document" if raw.nil?

      reason = object["finish_reason"]?
      finish_reason = reason.try { |raw_reason| raw_reason.raw.nil? ? nil : Crig::Completion::FinishReason.from_json(raw_reason.to_json) }

      CompletionResponse(JSON::Any).new(
        choice,
        usage,
        raw,
        reported(object["message_id"]?.try(&.as_s?)),
        reported(object["response_id"]?.try(&.as_s?)),
        reported(object["model"]?.try(&.as_s?)),
        finish_reason,
        reported(object["provider_request_id"]?.try(&.as_s?)),
        provider,
        normalized_raw: raw,
        api: reported(object["api"]?.try(&.as_s?)),
        origin: origin,
        error: object["error"]?.try(&.as_s?),
        aborted: object["aborted"]?.try(&.as_s?),
        accepts_unknown_finish_reasons: object["accepts_unknown_finish_reasons"]?.try(&.as_bool) || false,
      )
    end
  end
end
