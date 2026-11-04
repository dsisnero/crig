require "json"
require "./error_kind"
require "./error_detail"
require "./provider_response"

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
    include JSON::Serializable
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
    @[JSON::Field(emit_null: false)]
    getter detail : ErrorDetail?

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
    )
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
    ) : self
      ErrorReport.new(
        kind, message, retryable, code, http_status, refusal,
        source_chain, request_id, provider_response, detail,
      )
    end
  end
end
