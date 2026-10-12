require "json"

module Crig
  class ProviderResponseError
    include JSON::Serializable

    getter status : Int32?
    getter body : String
    getter provider_request_id : String?
    @[JSON::Field(emit_null: false)]
    getter code : String?
    @[JSON::Field(emit_null: false)]
    getter transient : Bool?
    @[JSON::Field(emit_null: false)]
    getter refusal : Bool?
    @[JSON::Field(ignore: true)]
    getter headers : HTTP::Headers?

    def initialize(
      @status : Int32? = nil,
      @body : String = "",
      @provider_request_id : String? = nil,
      @headers : HTTP::Headers? = nil,
      @code : String? = nil,
      @transient : Bool? = nil,
      @refusal : Bool? = nil,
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

    private def copy(
      status : Int32? = @status,
      body : String = @body,
      provider_request_id : String? = @provider_request_id,
      headers : HTTP::Headers? = @headers,
      code : String? = @code,
      transient : Bool? = @transient,
      refusal : Bool? = @refusal,
    ) : self
      self.class.new(
        status: status,
        body: body,
        provider_request_id: provider_request_id,
        headers: headers,
        code: code,
        transient: transient,
        refusal: refusal,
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
