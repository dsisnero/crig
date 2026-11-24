require "json"
require "./error_kind"
require "./error_report"
require "./provider_response"
require "./http_client"
require "./observe/adapter_error_boundary"
require "./operation/malformed_tool_input"
require "./completion/options/unsupported_option"

module Crig
  # A failed provider operation (upstream `error::ProviderError`, #2582, #2586):
  # completion, embedding, reranking, transcription, image or audio generation,
  # verification, model listing, or context caching. One type classifies every
  # operation, so a caller reads the same verdict, retryability and preserved
  # reply whichever operation failed — the thing the per-operation error enums
  # could not do.
  #
  # The constructor *is* the classification: the class keeps which failure it
  # is, and the kind, the display and the retry verdict are read from it, so a
  # fill (`with_provider_request_id` and friends) changes what the error says
  # exactly as upstream's payload-derived `Display` does.
  #
  # Divergences from upstream, registered in `plans/v43.md`: Crystal has no
  # `Result`, so a preserved body that is not JSON raises where upstream
  # returns `Err`; a wrapped reason is the exception's `cause`, which is how
  # the report's source chain is read.
  class ProviderError < Exception
    # The provider returned vectors of a width other than the one the caller
    # declared.
    record MismatchedDimensions,
      provider : String,
      requested : Int32,
      returned : Int32

    # Which failure this is. The kind alone cannot tell a preserved reply from
    # a rejected credential or an expired cache, and each renders differently.
    private enum Variant
      Http
      Json
      Url
      Request
      Response
      Provider
      ProviderResponse
      InvalidAuthentication
      CacheExpired
      MismatchedDimensions
      MalformedToolInput
      Relayed
      Truncated
      DuplicateCallId
      UnsupportedOption
    end

    @variant : Variant
    # The transport failure behind an `Http` classification.
    getter http_error : Crig::HttpClient::Error?
    # The closed tool call whose arguments did not parse.
    getter malformed_input : Crig::Operation::MalformedToolInput?
    # The report a relay delivered, when this failure is a relayed one.
    getter relayed : Crig::ErrorReport?
    # The context-cache handle an expired cache named.
    getter cache_name : String?
    # The width disagreement behind a mismatched-dimensions failure.
    getter dimensions : MismatchedDimensions?
    # The two calls the provider named alike.
    getter duplicate_id : String?
    # The option a wire or model refused, when this failure is that refusal.
    getter unsupported_option : Crig::Completion::Options::UnsupportedOption?

    # The message this failure carries before its classification prefix, when
    # it carries one (`Response` and `Provider` variants); nil otherwise.
    getter plain_message : String?
    @provider_response : Crig::ProviderResponseError?

    def initialize(
      @variant : Variant,
      @plain_message : String? = nil,
      @http_error : Crig::HttpClient::Error? = nil,
      @provider_response : Crig::ProviderResponseError? = nil,
      @malformed_input : Crig::Operation::MalformedToolInput? = nil,
      @relayed : Crig::ErrorReport? = nil,
      @cache_name : String? = nil,
      @dimensions : MismatchedDimensions? = nil,
      @duplicate_id : String? = nil,
      @unsupported_option : Crig::Completion::Options::UnsupportedOption? = nil,
      cause : Exception? = nil,
    )
      super(render, cause)
    end

    # A transport failure that produced no provider reply.
    def self.http(error : Crig::HttpClient::Error) : self
      new(Variant::Http, http_error: error)
    end

    # JSON serialization or deserialization failed.
    def self.json(error : Exception) : self
      new(Variant::Json, plain_message: error.message || error.class.name, cause: error)
    end

    # A URL could not be parsed.
    def self.url(reason : String) : self
      new(Variant::Url, plain_message: reason, cause: Exception.new(reason))
    end

    # A request that could not be built, for `reason`.
    def self.request(reason : String) : self
      new(Variant::Request, plain_message: reason, cause: Exception.new(reason))
    end

    # A request that could not be built because `reason` failed.
    def self.request(reason : Exception) : self
      new(Variant::Request, plain_message: reason.message || reason.class.name, cause: reason)
    end

    # The reply decoded but does not answer the request.
    def self.response(message : String) : self
      new(Variant::Response, plain_message: message)
    end

    # The provider reported a failure without a preserved reply.
    def self.provider(message : String) : self
      new(Variant::Provider, plain_message: message)
    end

    # The provider's reply, preserved: a non-success status with its body, a 2xx
    # error envelope, or a non-HTTP transport's error payload.
    def self.preserved(response : Crig::ProviderResponseError) : self
      new(Variant::ProviderResponse, provider_response: response)
    end

    # Preserves the status and verbatim body of a reply, including an error
    # envelope returned with a 2xx status.
    def self.from_http_response(status : Int32, body : String) : self
      preserved(Crig::ProviderResponseError.new(status: status, body: body))
    end

    # Preserves a verbatim provider error body with no HTTP status.
    def self.from_provider_body(body : String) : self
      preserved(Crig::ProviderResponseError.without_status(body))
    end

    # Converts a non-success reply the transport reported as an error into a
    # preserved one, keeping its status, body and headers. Every other transport
    # failure is `Http`.
    def self.from_transport_error(error : Crig::HttpClient::Error) : self
      if status = error.non_success_status
        return from_http_response(status, error.non_success_body || "")
          .with_response_headers(error.non_success_headers)
      end

      http(error)
    end

    # The provider rejected the configured credentials with 401 or 403.
    def self.invalid_authentication(response : Crig::ProviderResponseError) : self
      new(Variant::InvalidAuthentication, provider_response: response)
    end

    # A request for an existing context-cache handle answered 403 or 404. The
    # reply's body is the provider's explanation, which can name a cause other
    # than expiry.
    def self.cache_expired(name : String, response : Crig::ProviderResponseError) : self
      new(Variant::CacheExpired, provider_response: response, cache_name: name)
    end

    # The provider returned vectors of a width other than the declared one.
    def self.mismatched_dimensions(provider : String, requested : Int32, returned : Int32) : self
      new(
        Variant::MismatchedDimensions,
        dimensions: MismatchedDimensions.new(provider, requested, returned),
      )
    end

    # A tool block the provider declared complete carried input that is not
    # valid JSON.
    def self.malformed_tool_input(input : Crig::Operation::MalformedToolInput) : self
      new(Variant::MalformedToolInput, malformed_input: input)
    end

    # A failure a relay delivered as its report, such as a stream relayed over
    # the effect bus. It reports as the relayed report, unchanged.
    def self.relayed(report : Crig::ErrorReport) : self
      new(Variant::Relayed, relayed: report)
    end

    # The reply stopped before the provider ended it.
    def self.truncated : self
      new(Variant::Truncated)
    end

    # The provider named two tool calls of one reply with the same id.
    def self.duplicate_call_id(id : String) : self
      new(Variant::DuplicateCallId, duplicate_id: id)
    end

    # The wire or model cannot honour an option the request sets (upstream
    # `ProviderError::UnsupportedOption`, v0.44 #2750). It is a request failure,
    # not a reply's verdict, so it carries no preserved response.
    def self.unsupported_option(option : Crig::Completion::Options::UnsupportedOption) : self
      new(Variant::UnsupportedOption, unsupported_option: option)
    end

    # A 401 or 403 reply for a credential check is a verdict on the credential
    # rather than a provider failure (upstream `client/verify.rs`::
    # `authentication`), keeping the reply — status, body, headers, request id
    # — so a caller can still read what the server said. Every other failure,
    # a rejected credential included when it is not 401/403, is unchanged.
    def self.authentication(error : ProviderError) : self
      response = error.provider_response
      return error unless response && error.preserved_reply?

      case response.status
      when 401, 403
        invalid_authentication(response)
      else
        error
      end
    end

    # Whether this failure is the provider's preserved reply (upstream
    # `ProviderError::ProviderResponse`), rather than a verdict already read off
    # one: a rejected credential, an expired cache handle, or a report a relay
    # delivered.
    def preserved_reply? : Bool
      @variant.provider_response?
    end

    # Whether the reply stopped before the provider ended it (upstream
    # `ProviderError::Truncated`): the one failure worth another attempt
    # besides a transient transport fault or a retryable reply.
    def truncated? : Bool
      @variant.truncated?
    end

    # The classification this failure reports as. A relayed failure reports as
    # the report it delivered.
    def kind : ErrorKind
      case @variant
      in .http?                          then ErrorKind::Http
      in .json?                          then ErrorKind::Json
      in .url?                           then ErrorKind::Url
      in .request?, .unsupported_option? then ErrorKind::Request
      in .response?, .mismatched_dimensions?, .malformed_tool_input?, .truncated?, .duplicate_call_id?
        ErrorKind::Response
      in .provider?                                                     then ErrorKind::Provider
      in .provider_response?, .invalid_authentication?, .cache_expired? then ErrorKind::ProviderResponse
      in .relayed?                                                      then @relayed.try(&.kind) || ErrorKind::Other
      end
    end

    # The layer this failure was read at (upstream `ProviderError::boundary`):
    # a transport failure by its HTTP kind, a JSON or response failure as the
    # decode, a provider or provider-response failure as the provider's reply,
    # and every other failure as the request. An observation adapter files an
    # attempt under it, so a report's kind is never mistaken for where the
    # failure happened.
    def boundary : Crig::Observe::AdapterErrorBoundary
      if error = @http_error
        return Crig::Observe::AdapterErrorBoundary.from_http(error)
      end

      case kind
      in .json?, .response?
        Crig::Observe::AdapterErrorBoundary::Decode
      in .provider?, .provider_response?
        Crig::Observe::AdapterErrorBoundary::ProviderResponse
      in .http?, .url?, .request?, .tool?, .memory_backend?, .memory_policy?, .internal?,
         .cancelled?, .timeout?, .bus_closed?, .handler_unavailable?, .divergence?,
         .denied?, .other?
        Crig::Observe::AdapterErrorBoundary::Request
      end
    end

    # The one status → retryable table (upstream `error::retryable_status`),
    # which the preserved reply's own verdict shares.
    def self.retryable_status(status : Int32?) : Bool
      Crig::ProviderResponseError.retryable_status(status)
    end

    # Classifies the transport failures that carry no status (upstream
    # `error::transient_transport`): a request that never reached a decision, or
    # a stream that ended early, may succeed on another attempt, while a failure
    # to form the request or read the reply may not.
    def self.transient_transport(error : Crig::HttpClient::Error) : Bool
      case error.kind
      in .stream_ended?, .instance?
        true
      in .protocol?, .invalid_header_value?, .no_headers?, .invalid_content_type?
        false
      in .invalid_status_code?, .invalid_status_code_with_message?
        retryable_status(error.non_success_status)
      end
    end

    # Whether the same request may reasonably be retried: transport failures
    # classify by their kind, a preserved reply by its status, a relayed one by
    # the report it delivered, and a truncated reply is worth another attempt.
    # Every other failure — rejected credentials and expired caches included —
    # is not.
    def retryable? : Bool
      case @variant
      in .http?
        error = @http_error
        error ? self.class.transient_transport(error) : false
      in .truncated?
        true
      in .provider_response?
        @provider_response.try(&.retryable?) == true
      in .relayed?
        @relayed.try(&.retryable?) == true
      in .json?, .url?, .request?, .response?, .provider?, .invalid_authentication?,
         .cache_expired?, .mismatched_dimensions?, .malformed_tool_input?, .duplicate_call_id?,
         .unsupported_option?
        false
      end
    end

    # ameba:enable Naming/QueryBoolMethods

    # Whether this failure is a context cache that expired or was deleted
    # underneath its holder (a `403`/`404` for an existing `cachedContents`
    # handle, upstream #2379). A cache book asks this to tell a cache that is
    # already gone — which counts as deleted — from a delete that really failed.
    def cache_expired? : Bool
      @variant.cache_expired?
    end

    # The preserved provider reply, when this failure carries one: its own, or
    # the one a relayed report delivered.
    def provider_response : Crig::ProviderResponseError?
      @provider_response || @relayed.try(&.provider_response)
    end

    # The preserved reply's body.
    def provider_response_body : String?
      provider_response.try(&.body)
    end

    # The preserved reply's body parsed as JSON: nil when there is none or it is
    # empty, and a raise when it is not valid JSON (upstream returns `Err`).
    def provider_response_json : JSON::Any?
      body = provider_response_body
      return if body.nil? || body.empty?

      JSON.parse(body)
    end

    # The preserved reply's HTTP status; it may be a 2xx for an error envelope.
    def provider_response_status : Int32?
      provider_response.try(&.status)
    end

    # The provider's transport request id, when the reply carried one.
    def provider_request_id : String?
      provider_response.try(&.provider_request_id)
    end

    # The preserved reply's headers, or the relayed report's. nil means the
    # transport captured none.
    def provider_response_headers : HTTP::Headers?
      provider_response.try(&.headers)
    end

    # Fills an absent request id on the preserved reply, ignoring an empty one.
    def with_provider_request_id(request_id : String?) : self
      map_response do |response|
        response.provider_request_id ? response : response.with_provider_request_id(request_id)
      end
    end

    # Fills absent headers on the preserved reply.
    def with_response_headers(headers : HTTP::Headers?) : self
      map_response do |response|
        response.headers ? response : response.with_headers(headers)
      end
    end

    # Attaches the HTTP status a transport reported beside a reply preserved
    # without one, so it classifies by status. A captured status is kept.
    def with_provider_status(status : Int32?) : self
      map_response(&.with_status(status))
    end

    # Attaches the provider's machine-readable code for the failure.
    def with_provider_code(code : String?) : self
      map_response(&.with_code(code))
    end

    # Records where the reply was read from on the preserved reply, for a
    # diagnostic a caller logs (upstream `ProviderResponseError::route`). It
    # never serializes with the reply.
    def with_provider_route(route : String?) : self
      map_response(&.with_route(route))
    end

    # Replaces the preserved reply's transport retry verdict, used when its
    # status is absent or successful.
    def with_transient(transient : Bool?) : self
      map_response(&.with_transient(transient))
    end

    # The wire form of this failure.
    def report : Crig::ErrorReport
      if report = @relayed
        return report
      end

      response = @provider_response
      Crig::ErrorReport.new(
        kind: kind,
        message: render,
        retryable: retryable?,
        code: response.try(&.machine_code),
        http_status: response.try(&.status),
        refusal: response.try(&.refusal?) == true,
        source_chain: ProviderError.cause_chain(cause),
        request_id: response.try(&.provider_request_id),
        provider_response: response,
        detail: @malformed_input.try { |input| Crig::ErrorDetail.malformed_tool_input(input) },
      )
    end

    # What the failure says, derived from what it carries.
    private def render : String
      case @variant
      in .http?
        "HttpError: #{error_text(@http_error)}"
      in .json?
        "JsonError: #{@plain_message}"
      in .url?
        "UrlError: #{@plain_message}"
      in .request?
        "RequestError: #{@plain_message}"
      in .response?
        "ResponseError: #{@plain_message}"
      in .provider?
        "ProviderError: #{@plain_message}"
      in .provider_response?
        "ProviderResponseError: #{@provider_response.try(&.to_s)}"
      in .invalid_authentication?
        "invalid authentication: #{@provider_response.try(&.to_s)}"
      in .cache_expired?
        "cached content `#{@cache_name}` is expired or was deleted: #{@provider_response.try(&.body)}"
      in .mismatched_dimensions?
        dimensions = @dimensions
        "#{dimensions.try(&.provider)} embedding response returned " \
        "#{dimensions.try(&.returned)}-dimension vectors, but the model was created with " \
        "#{dimensions.try(&.requested)} dimensions; this provider does not resize embeddings"
      in .malformed_tool_input?
        input = @malformed_input
        "tool call `#{input.try(&.tool_name)}` arrived with malformed JSON input: #{input.try(&.detail)}"
      in .relayed?
        @relayed.try(&.message) || ""
      in .truncated?
        "ResponseError: the reply ended before the provider ended it"
      in .duplicate_call_id?
        "ResponseError: the provider named two tool calls `#{@duplicate_id}`"
      in .unsupported_option?
        "RequestError: #{@unsupported_option.try(&.message)}"
      end
    end

    private def error_text(error : Crig::HttpClient::Error?) : String
      return "unknown transport failure" unless error

      error.message || error.class.name
    end

    private def map_response(& : Crig::ProviderResponseError -> Crig::ProviderResponseError) : self
      if response = @provider_response
        return ProviderError.new(
          @variant,
          plain_message: @plain_message,
          http_error: @http_error,
          provider_response: yield(response),
          malformed_input: @malformed_input,
          cache_name: @cache_name,
          dimensions: @dimensions,
          duplicate_id: @duplicate_id,
          cause: cause,
        )
      end
      if report = @relayed
        response = report.provider_response
        return self unless response

        return ProviderError.relayed(report.with_mapped_response(yield(response)))
      end
      self
    end

    protected def self.cause_chain(reason : Exception?) : Array(String)
      Crig::ErrorReport.source_chain(reason)
    end
  end
end
