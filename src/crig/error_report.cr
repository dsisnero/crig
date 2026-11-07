require "json"
require "./error_kind"
require "./error_detail"
require "./provider_response"

# `Tool::ToolErrorKind` is deliberately not required here: `Crig::Tool` is a
# generic module declared in `tool.cr`, which cannot be loaded before the
# report's dependents (its `include`s need later files), and opening the module
# non-generically first is a compile error. The kind resolves program-wide.

module Crig
  # A failure crossing a wire boundary (upstream `error::ErrorReport`, #2582):
  # the classification, the retry verdict, the message, and whatever the
  # provider said — status, body, request id — plus the structured diagnostic a
  # consumer may route on.
  #
  # The verdict is decided where the error is converted, from the source's own
  # classification: a refusal is never retryable, a non-success status is
  # classified by `ProviderError.retryable_status`, and otherwise the
  # transport's `transient` verdict decides. `message` is the source's display;
  # `source_chain` is the display of each cause below it, outermost first.
  struct ErrorReport
    include ProviderResponseHelpers

    # Normalized classification.
    getter kind : ErrorKind
    # Whether the same operation may reasonably be retried.
    # ameba:disable Naming/QueryBoolMethods
    getter retryable : Bool
    # ameba:enable Naming/QueryBoolMethods
    # Human-readable description, exactly as the error rendered it.
    getter message : String
    # A provider- or tool-specific machine code, when one was reported. It is
    # always on the wire, null when absent (upstream's `Option` without a skip).
    @[JSON::Field(emit_null: true)]
    getter code : String?
    # The HTTP status, when the failure had one; always on the wire, null when
    # absent.
    @[JSON::Field(emit_null: true)]
    getter http_status : Int32?
    # The failure was an intentional refusal rather than a fault.
    # ameba:disable Naming/QueryBoolMethods
    getter refusal : Bool
    # ameba:enable Naming/QueryBoolMethods
    # The display of each cause below the error, outermost first.
    getter source_chain : Array(String)
    # The provider's request id, when the failure had a reply that carried one.
    @[JSON::Field(emit_null: false)]
    getter request_id : String?
    # The preserved provider failure response, including its status, body,
    # headers and request id. Headers are the transport's own and never
    # serialize with the report.
    @[JSON::Field(emit_null: false)]
    getter provider_response : ProviderResponseError?
    # Optional structured recovery diagnostic.
    getter detail : ErrorDetail?
    # The tool's own classification, when this report is a tool failure
    # (upstream `ErrorKind::Tool(ToolErrorKind)`). A Crystal enum holds no
    # data, so the payload travels beside the kind and the report writes it as
    # upstream serializes it: `{"kind":{"tool":"timeout"}}`.
    getter tool_kind : Tool::ToolErrorKind?

    def initialize(
      @kind : ErrorKind,
      @message : String,
      @retryable : Bool = false,
      @code : String? = nil,
      @http_status : Int32? = nil,
      @refusal : Bool = false,
      @source_chain : Array(String) = [] of String,
      @request_id : String? = nil,
      @provider_response : ProviderResponseError? = nil,
      @detail : ErrorDetail? = nil,
      @tool_kind : Tool::ToolErrorKind? = nil,
    )
      # Upstream's `Tool` variant always carries its kind and no other variant
      # does; a pair that disagrees is a construction error, not a report.
      if @kind.tool? != !@tool_kind.nil?
        raise ArgumentError.new(
          @kind.tool? ? "a tool error report must name its tool kind" : "only a tool error report names a tool kind",
        )
      end
    end

    # Restate the message (upstream's struct-update equivalent): a wrapper that
    # keeps an inner failure's classification still says what it was doing.
    def with_message(message : String) : self
      copy(message: message)
    end

    # Restate the source chain, for the same reason as `with_message`.
    def with_source_chain(source_chain : Array(String)) : self
      copy(source_chain: source_chain)
    end

    # Set the retry verdict.
    def with_retryable(retryable : Bool) : self
      copy(retryable: retryable)
    end

    # Set the machine code.
    def with_code(code : String?) : self
      copy(code: code)
    end

    # Set the HTTP status.
    def with_http_status(status : Int32) : self
      copy(http_status: status)
    end

    # Mark the report as an intentional refusal.
    def refused : self
      copy(refusal: true)
    end

    # Attach the provider's request id.
    def with_request_id(request_id : String?) : self
      copy(request_id: request_id)
    end

    # Attach the preserved provider reply.
    def with_provider_response(response : ProviderResponseError?) : self
      copy(provider_response: response)
    end

    # Attach a typed diagnostic.
    def with_detail(detail : ErrorDetail?) : self
      copy(detail: detail)
    end

    # This report with its preserved reply replaced, restating what the reply
    # says: the facts a fill adds reach the report's own fields too. A value the
    # report already held wins.
    def with_mapped_response(response : ProviderResponseError) : self
      copy(
        code: @code || response.machine_code,
        http_status: @http_status || response.status,
        refusal: @refusal || response.refusal == true,
        request_id: @request_id || response.provider_request_id,
        provider_response: response,
      )
    end

    # Whether the same operation may reasonably be retried: the verdict decided
    # where the failure was converted.
    def retryable? : Bool
      @retryable
    end

    # The preserved reply's body: an empty body is `""`, while
    # `provider_response_json` maps it to nil.
    def provider_response_body : String?
      @provider_response.try(&.body)
    end

    # The preserved reply's HTTP status. It may be a 2xx for an error envelope.
    def provider_response_status : Int32?
      @provider_response.try(&.status)
    end

    # The provider's transport request id, when the reply carried one.
    def provider_request_id : String?
      @provider_response.try(&.provider_request_id)
    end

    # The preserved reply's headers. nil means not captured, as for non-HTTP
    # transports and replies built from only a status and body.
    def provider_response_headers : HTTP::Headers?
      @provider_response.try(&.headers)
    end

    def to_s(io : IO) : Nil
      io << @message
    end

    # The display of each cause below `reason`, outermost first (upstream
    # `error::source_chain`). Crystal reads them off the exception's `cause`.
    def self.source_chain(reason : Exception?) : Array(String)
      chain = [] of String
      current = reason
      while current
        chain << (current.message || current.class.name)
        current = current.cause
      end
      chain
    end

    # Every field as upstream writes it: `code` and `http_status` always on the
    # wire (null when absent), the rest only when they carry something. A tool
    # failure states its kind as an object, which is what upstream's externally
    # tagged enum serializes.
    def to_json(json : JSON::Builder) : Nil
      json.object do
        json.field "kind" do
          if tool_kind = @tool_kind
            json.object { json.field "tool", tool_kind.as_str }
          else
            json.string(@kind.code)
          end
        end
        json.field "retryable", @retryable
        json.field "message", @message
        json.field "code", @code
        json.field "http_status", @http_status
        json.field "refusal", @refusal
        json.field "source_chain", @source_chain
        json.field "request_id", @request_id if @request_id
        json.field "provider_response", @provider_response if @provider_response
        json.field "detail", @detail if @detail
      end
    end

    # Reads what `#to_json` writes, requiring the fields a report cannot be
    # without and accepting a bare kind code or a tool kind object.
    # ameba:disable Metrics/CyclomaticComplexity
    def self.new(pull : JSON::PullParser)
      kind : ErrorKind? = nil
      tool_kind : Tool::ToolErrorKind? = nil
      message : String? = nil
      retryable : Bool? = nil
      refusal : Bool? = nil
      source_chain : Array(String)? = nil
      code : String? = nil
      http_status : Int32? = nil
      request_id : String? = nil
      provider_response : ProviderResponseError? = nil
      detail : ErrorDetail? = nil

      pull.read_object do |key|
        case key
        when "kind"
          if pull.kind.begin_object?
            pull.read_object do |nested|
              case nested
              when "tool"
                kind = ErrorKind::Tool
                tool_kind = Tool::ToolErrorKind.from_str(pull.read_string)
              else
                pull.skip
              end
            end
          else
            kind = ErrorKind.from_code(pull.read_string)
          end
        when "message"           then message = pull.read_string
        when "retryable"         then retryable = pull.read_bool
        when "refusal"           then refusal = pull.read_bool
        when "source_chain"      then source_chain = Array(String).new(pull)
        when "code"              then code = pull.read_null_or { pull.read_string }
        when "http_status"       then http_status = pull.read_null_or { pull.read_int.to_i }
        when "request_id"        then request_id = pull.read_null_or { pull.read_string }
        when "provider_response" then provider_response = pull.read_null_or { ProviderResponseError.new(pull) }
        when "detail"            then detail = pull.read_null_or { ErrorDetail.new(pull) }
        else                          pull.skip
        end
      end

      new(
        require_field(kind, "kind"),
        require_field(message, "message"),
        retryable: require_field(retryable, "retryable"),
        code: code,
        http_status: http_status,
        refusal: require_field(refusal, "refusal"),
        source_chain: require_field(source_chain, "source_chain"),
        request_id: request_id,
        provider_response: provider_response,
        detail: detail,
        tool_kind: tool_kind,
      )
    end

    private def self.require_field(value : T?, name : String) : T forall T
      return value unless value.nil?

      raise JSON::ParseException.new("missing field '#{name}'", 0, 0)
    end

    # ameba:enable Metrics/CyclomaticComplexity

    private def copy(
      kind : ErrorKind = @kind,
      message : String = @message,
      retryable : Bool = @retryable,
      code : String? = @code,
      http_status : Int32? = @http_status,
      refusal : Bool = @refusal,
      source_chain : Array(String) = @source_chain,
      request_id : String? = @request_id,
      provider_response : ProviderResponseError? = @provider_response,
      detail : ErrorDetail? = @detail,
      tool_kind : Tool::ToolErrorKind? = @tool_kind,
    ) : self
      ErrorReport.new(
        kind, message, retryable, code, http_status, refusal,
        source_chain, request_id, provider_response, detail, tool_kind,
      )
    end
  end
end
