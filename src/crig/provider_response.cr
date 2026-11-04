require "json"

module Crig
  class ProviderResponseError
    include JSON::Serializable

    # Always on the wire, null when the transport captured none (upstream's
    # `Option` field without a skip).
    @[JSON::Field(emit_null: true)]
    getter status : Int32?
    getter body : String
    @[JSON::Field(emit_null: true)]
    getter provider_request_id : String?
    @[JSON::Field(emit_null: false)]
    getter code : String?
    @[JSON::Field(emit_null: false)]
    getter transient : Bool?
    @[JSON::Field(emit_null: false)]
    getter refusal : Bool?
    @[JSON::Field(ignore: true)]
    getter headers : HTTP::Headers?
    # The provider and request path the reply answered, when the operation
    # records them for diagnostics (model listing does). It is the caller's
    # context rather than the provider's reply, so it never serializes.
    @[JSON::Field(ignore: true)]
    getter route : String?

    def initialize(
      @status : Int32? = nil,
      @body : String = "",
      @provider_request_id : String? = nil,
      @headers : HTTP::Headers? = nil,
      @code : String? = nil,
      @transient : Bool? = nil,
      @refusal : Bool? = nil,
      @route : String? = nil,
    )
    end

    def self.without_status(body : String, headers : HTTP::Headers? = nil) : self
      new(status: nil, body: body, headers: headers)
    end

    def with_provider_request_id(request_id : String?) : self
      copy(provider_request_id: request_id.presence)
    end

    def with_headers(headers : HTTP::Headers?) : self
      return self if headers.nil? || @headers

      copy(headers: headers)
    end

    # Records where the reply was read from, for a diagnostic a caller logs.
    def with_route(route : String?) : self
      copy(route: route)
    end

    # The provider's error code, read back off the body (upstream #2500).
    def with_code(code : String?) : self
      copy(code: code)
    end

    # Whether the transport considers this failure transient and worth a retry.
    def with_transient(transient : Bool?) : self
      copy(transient: transient)
    end

    # Whether this is the provider's final verdict on the content.
    def with_refusal(refusal : Bool?) : self
      copy(refusal: refusal)
    end

    # Attach the HTTP status a transport reported beside a reply that was first
    # preserved without one. A status already captured wins.
    def with_status(status : Int32?) : self
      return self if @status

      copy(status: status)
    end

    # The provider's own machine-readable code for the failure: the transport's
    # explicit code when it gave one, else the code the body names
    # (`body_code`).
    def machine_code : String?
      @code.presence || self.class.body_code(@body)
    end

    # False for refusals. Otherwise a non-success HTTP status is classified by
    # `retryable_status`, and an absent or successful status defers to the
    # transport's `transient` verdict (defaulting to false).
    def retryable? : Bool
      return false if @refusal == true

      if (status = @status) && !(200..299).includes?(status)
        self.class.retryable_status(status)
      else
        @transient == true
      end
    end

    # Non-success statuses a caller may reasonably retry: 408, 425, 429, and
    # the 5xx family.
    def self.retryable_status(status : Int32?) : Bool
      return false if status.nil?

      case status
      when 408, 425, 429 then true
      when 500..599      then true
      else                    false
      end
    end

    # The first nonempty string at `error.code`, `error.status`, or
    # `error.type`, in that order. Invalid JSON, non-string fields, and missing
    # envelopes name no code.
    def self.body_code(body : String) : String?
      value =
        begin
          JSON.parse(body)
        rescue JSON::ParseException
          return
        end
      error = value.as_h?.try { |object| object["error"]? }
      return if error.nil?

      {"code", "status", "type"}.each do |field|
        code = error.as_h?.try { |object| object[field]? }.try(&.as_s?)
        return code if code && !code.empty?
      end
      nil
    end

    private def copy(
      status : Int32? = @status,
      body : String = @body,
      provider_request_id : String? = @provider_request_id,
      headers : HTTP::Headers? = @headers,
      code : String? = @code,
      transient : Bool? = @transient,
      refusal : Bool? = @refusal,
      route : String? = @route,
    ) : self
      self.class.new(
        status: status,
        body: body,
        provider_request_id: provider_request_id,
        headers: headers,
        code: code,
        transient: transient,
        refusal: refusal,
        route: route,
      )
    end

    def self.status_description(status : Int32) : String
      HTTP::Status.new(status).description || "Unknown Status"
    end

    def to_s(io : IO) : Nil
      if s = @status
        io << "status " << s << ' ' << self.class.status_description(s) << ": " << @body
      else
        io << @body
      end
      io << " (request id: #{@provider_request_id})" if @provider_request_id
      io << " [#{@route}]" if @route
    end
  end

  module ProviderResponseHelpers
    # Returns the raw provider response body when available via ProviderResponse or HttpError.
    abstract def provider_response_body : String?

    # Parses the provider response body as JSON. An invalid preserved body is
    # a parsing error; only an absent or empty body maps to nil.
    def provider_response_json : JSON::Any?
      body = provider_response_body
      return if body.nil? || body.empty?
      JSON.parse(body)
    end

    # Returns the HTTP status code when preserved.
    abstract def provider_response_status : Int32?

    def provider_request_id : String?
      nil
    end

    def provider_response_headers : HTTP::Headers?
      nil
    end
  end
end
