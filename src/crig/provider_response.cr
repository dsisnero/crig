require "json"

module Crig
  class ProviderResponseError
    # The fields the stored form has (upstream's `ProviderResponseErrorWire`).
    # A record that names another one is a different format and is refused
    # (upstream's `#[serde(deny_unknown_fields)]`): the headers and the route
    # are volatile transport and caller facts, not part of the reply's identity.
    WIRE_FIELDS = %w[status body provider_request_id code transient refusal]

    # The HTTP status of the provider's reply, when the transport captured it
    # alongside the body.
    getter status : Int32?
    # The raw body the provider returned, never a generated diagnostic.
    getter body : String
    # The transport's request id for this reply, when one was captured.
    getter provider_request_id : String?
    # The captured response headers, including rate-limit metadata. Nil means
    # *not captured* rather than an empty set.
    getter headers : HTTP::Headers?
    # The provider's own machine-readable code, when the transport reported one
    # apart from the body (a gRPC status name, an AWS exception type).
    getter code : String?
    # The transport's retry verdict, used when the status is absent or
    # successful.
    getter transient : Bool?
    # Whether the reply is the provider's verdict on the content. Refusals are
    # never retryable.
    getter? refusal : Bool
    # The provider and request path the reply answered, when the operation
    # records them for diagnostics (model listing does). It is the caller's
    # context rather than the provider's reply, so it never serializes.
    getter route : String?

    def initialize(
      @status : Int32? = nil,
      @body : String = "",
      @provider_request_id : String? = nil,
      @headers : HTTP::Headers? = nil,
      @code : String? = nil,
      @transient : Bool? = nil,
      @refusal : Bool = false,
      @route : String? = nil,
    )
    end

    def self.without_status(body : String, headers : HTTP::Headers? = nil) : self
      new(status: nil, body: body, headers: headers)
    end

    def with_provider_request_id(request_id : String?) : self
      copy(provider_request_id: request_id.presence)
    end

    # Replaces the captured headers (upstream assigns, so a nil clears them).
    # Keeping the first capture is the caller's rule, not this one:
    # `ProviderError#with_response_headers` and `EmbeddingError#with_response_headers`
    # both guard before calling here.
    def with_headers(headers : HTTP::Headers?) : self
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
      copy(refusal: refusal == true)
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
      return false if @refusal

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
      refusal : Bool = @refusal,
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

    # The stored form: the identity, never the headers or the route, so a
    # replay record stays stable. `status`, `body` and `provider_request_id`
    # are always written (null included); `code` and `transient` only when set;
    # `refusal` only when true (upstream's `skip_serializing_if`).
    def to_json(json : JSON::Builder) : Nil
      json.object do
        json.field "status", @status
        json.field "body", @body
        json.field "provider_request_id", @provider_request_id
        json.field "code", @code unless @code.nil?
        json.field "transient", @transient unless @transient.nil?
        json.field "refusal", true if @refusal
      end
    end

    def self.new(pull : JSON::PullParser) : self
      location = pull.location
      from_json_value(JSON::Any.new(pull), location)
    end

    def self.from_json(string : String) : self
      from_json_value(JSON.parse(string))
    end

    # A stored reply, checked: only the wire's fields, the body present, and a
    # status an HTTP response can actually have (upstream's `StatusCode::from_u16`,
    # which refuses anything outside 100..999).
    def self.from_json_value(
      value : JSON::Any,
      location : {Int32, Int32} = {1, 1},
    ) : self
      object = value.as_h? || raise invalid_wire("a provider response must be an object", location)
      object.each_key do |key|
        next if WIRE_FIELDS.includes?(key)

        raise invalid_wire("unknown field `#{key}` in a stored provider response", location)
      end
      new(
        status: stored_status(object["status"]?, location),
        body: required_string(object, "body", location),
        provider_request_id: optional_string(object, "provider_request_id", location),
        code: optional_string(object, "code", location),
        transient: optional_bool(object, "transient", location),
        refusal: optional_bool(object, "refusal", location) == true,
      )
    end

    private def self.stored_status(value : JSON::Any?, location : {Int32, Int32}) : Int32?
      return if value.nil? || value.raw.nil?

      status = value.as_i? || raise invalid_wire("a provider response's status must be a number", location)
      unless 100 <= status <= 999
        raise invalid_wire("`#{status}` is not an HTTP status", location)
      end
      status.to_i
    end

    private def self.required_string(object : Hash(String, JSON::Any), key : String, location : {Int32, Int32}) : String
      value = object[key]? || raise invalid_wire("a provider response requires its `#{key}`", location)
      value.as_s? || raise invalid_wire("a provider response's `#{key}` must be a string", location)
    end

    private def self.optional_string(object : Hash(String, JSON::Any), key : String, location : {Int32, Int32}) : String?
      value = object[key]?
      return if value.nil? || value.raw.nil?

      value.as_s? || raise invalid_wire("a provider response's `#{key}` must be a string", location)
    end

    private def self.optional_bool(object : Hash(String, JSON::Any), key : String, location : {Int32, Int32}) : Bool?
      value = object[key]?
      return if value.nil? || value.raw.nil?

      value.as_bool? || raise invalid_wire("a provider response's `#{key}` must be a boolean", location)
    end

    private def self.invalid_wire(message : String, location : {Int32, Int32}) : JSON::ParseException
      JSON::ParseException.new(message, location[0], location[1])
    end

    # Structural equality (upstream derives `PartialEq`/`Eq`): every captured
    # fact, headers and route included.
    def ==(other : self) : Bool
      @status == other.status && @body == other.body &&
        @provider_request_id == other.provider_request_id &&
        @headers == other.headers && @code == other.code &&
        @transient == other.transient && @refusal == other.refusal? &&
        @route == other.route
    end

    def hash(hasher)
      {@status, @body, @provider_request_id, @code, @transient, @refusal}.hash(hasher)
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
