require "../provider_error"

module Crig
  module Model
    struct Model
      include JSON::Serializable

      getter id : String
      getter name : String?
      getter description : String?
      @[JSON::Field(key: "type")]
      getter type : String?
      getter created_at : Int64?
      getter owned_by : String?
      getter context_length : Int32?
      # Provider-reported output-token ceiling, or `nil` when unreported.
      # Distinct from context length and not automatically applied to requests.
      getter max_output_tokens : Int32?

      def initialize(
        @id : String,
        @name : String? = nil,
        @description : String? = nil,
        @type : String? = nil,
        @created_at : Int64? = nil,
        @owned_by : String? = nil,
        @context_length : Int32? = nil,
        @max_output_tokens : Int32? = nil,
      )
      end

      def self.from_id(id : String) : self
        new(id)
      end

      def display_name : String
        @name || @id
      end

      def to_s(io : IO) : Nil
        io << display_name
      end
    end

    struct ModelList
      include JSON::Serializable
      include Enumerable(Model)

      getter data : Array(Model)

      def initialize(@data : Array(Model))
      end

      def empty? : Bool
        @data.empty?
      end

      # ameba:disable Naming/PredicateName
      def is_empty : Bool
        empty?
      end

      # ameba:enable Naming/PredicateName

      def len : Int32
        @data.size
      end

      def iter : ModelIter
        ModelIter.new(@data)
      end

      def into_iter : ModelIntoIter
        ModelIntoIter.new(@data)
      end

      def each(& : Model ->) : Nil
        @data.each do |model|
          yield model
        end
      end
    end

    struct ModelIter
      include Iterator(Model)

      def initialize(@data : Array(Model), @index : Int32 = 0)
      end

      def next : Model | Iterator::Stop
        model = @data[@index]?
        return stop unless model

        @index += 1
        model
      end
    end

    struct ModelIntoIter
      include Iterator(Model)

      def initialize(data : Array(Model))
        @data = data.dup
        @index = 0
      end

      def next : Model | Iterator::Stop
        model = @data[@index]?
        return stop unless model

        @index += 1
        model
      end
    end

    struct ModelListingError
      include JSON::Serializable

      enum Kind
        ApiError
        RequestError
        ParseError
        AuthError
        RateLimitError
        ServiceUnavailable
        UnknownError
      end

      getter kind : Kind
      getter status_code : Int32?
      getter message : String

      def initialize(@kind : Kind, @message : String, @status_code : Int32? = nil)
      end

      def self.api_error(status_code : Int32, message : String) : self
        new(Kind::ApiError, message, status_code)
      end

      def self.request_error(message : String) : self
        new(Kind::RequestError, message)
      end

      def self.parse_error(message : String) : self
        new(Kind::ParseError, message)
      end

      def self.auth_error(message : String) : self
        new(Kind::AuthError, message)
      end

      def self.rate_limit_error(message : String) : self
        new(Kind::RateLimitError, message)
      end

      def self.service_unavailable(message : String) : self
        new(Kind::ServiceUnavailable, message)
      end

      def self.unknown_error(message : String) : self
        new(Kind::UnknownError, message)
      end

      RESPONSE_BODY_PREVIEW_LIMIT = 2048

      def self.api_error_with_context(provider : String, path : String, status_code : Int32, body : Bytes) : self
        message = format_response_context(provider, path, "status=#{status_code}", body)
        api_error(status_code, message)
      end

      def self.parse_error_with_context(provider : String, path : String, parse_error : String, body : Bytes) : self
        message = format_response_context(provider, path, "parse_error=#{parse_error}", body)
        parse_error(message)
      end

      def self.format_response_body_preview(body : Bytes) : String
        preview_len = {body.size, RESPONSE_BODY_PREVIEW_LIMIT}.min
        # Upstream previews through `String::from_utf8_lossy`: a body that is not
        # valid UTF-8 keeps its length but every bad sequence becomes U+FFFD, so
        # the error's own message stays a valid string.
        preview = String.new(body[0, preview_len]).scrub

        if body.size > RESPONSE_BODY_PREVIEW_LIMIT
          preview += "\n...<truncated #{body.size - RESPONSE_BODY_PREVIEW_LIMIT} bytes>"
        end

        preview
      end

      private def self.format_response_context(provider : String, path : String, details : String, body : Bytes) : String
        "provider=#{provider}\npath=#{path}\n#{details}\nbody_bytes=#{body.size}\nresponse_body_preview:\n#{format_response_body_preview(body)}"
      end

      def to_s(io : IO) : Nil
        case @kind
        in .api_error?
          io << "API error (status " << @status_code << "): " << @message
        in .request_error?
          io << "Request error: " << @message
        in .parse_error?
          io << "Parse error: " << @message
        in .auth_error?
          io << "Authentication error: " << @message
        in .rate_limit_error?
          io << "Rate limit error: " << @message
        in .service_unavailable?
          io << "Service unavailable: " << @message
        in .unknown_error?
          io << "Unknown error: " << @message
        end
      end
    end
  end

  module Model
    # Adds the provider and request path to a failed listing (upstream
    # `model::listing::with_route`): a preserved reply records them as its
    # route — its display then appends them, and serialization omits them — and
    # a decode failure becomes a response error naming them beside a bounded
    # preview of the body it could not read. Every other failure is unchanged.
    def self.with_route(error : Crig::ProviderError, provider : String, path : String) : Crig::ProviderError
      return error.with_provider_route("provider=#{provider} path=#{path}") if error.preserved_reply?

      if error.kind.json?
        return Crig::ProviderError.response(response_context(provider, path, error.message.to_s))
      end
      if error.kind.response?
        return Crig::ProviderError.response(
          response_context(provider, path, error.plain_message || error.message.to_s),
        )
      end

      error
    end

    # The context a listing decode failure names: where the page was read from,
    # what failed, and a bounded preview of the body.
    private def self.response_context(provider : String, path : String, body : String) : String
      bytes = body.to_slice
      preview = ModelListingError.format_response_body_preview(bytes)
      "provider=#{provider}\npath=#{path}\nparse_error\nbody_bytes=#{bytes.size}\n" \
      "response_body_preview:\n#{preview}"
    end
  end

  alias ModelInfo = Model::Model
  alias ModelList = Model::ModelList
  alias ModelListingError = Model::ModelListingError
end
