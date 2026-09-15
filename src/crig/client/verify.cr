module Crig
  module Client
    class VerifyError < Exception
      getter provider_response : ProviderResponseError?

      def initialize(message : String, @provider_response : ProviderResponseError? = nil)
        super(message)
      end

      def self.invalid_authentication : self
        new("invalid authentication")
      end

      def self.provider_error(message : String) : self
        new("provider error: #{message}")
      end

      def self.http_error(message : String) : self
        new("http error: #{message}")
      end

      def self.from_http_response(status : Int32, body : String, headers : HTTP::Headers? = nil) : self
        pr = ProviderResponseError.new(status: status, body: body, headers: headers)
        if 200 <= status && status < 300
          new("ProviderResponseError", provider_response: pr)
        else
          new("http error: #{status} #{body}", provider_response: pr)
        end
      end

      def self.from_http_response_with_request_id(status : Int32, body : String, provider_request_id : String?) : self
        pr = ProviderResponseError.new(status: status, body: body)
          .with_provider_request_id(provider_request_id)
        new("ProviderResponseError: #{pr}", provider_response: pr)
      end

      def self.from_provider_body(body : String) : self
        new("ProviderResponseError", provider_response: ProviderResponseError.without_status(body))
      end

      def with_response_headers(headers : HTTP::Headers?) : self
        return self unless response = @provider_response

        captured = response.with_headers(headers)
        return self if captured.same?(response)

        VerifyError.new(message || "", captured)
      end

      include Crig::ProviderResponseHelpers

      def provider_response_body : String?
        @provider_response.try(&.body)
      end

      def provider_response_status : Int32?
        @provider_response.try(&.status)
      end

      def provider_response_headers : HTTP::Headers?
        @provider_response.try(&.headers)
      end

      def provider_request_id : String?
        @provider_response.try(&.provider_request_id)
      end
    end

    module VerifyClient
      abstract def verify : Nil

      def verify_async : Channel(Crig::Concurrency::Result(Nil))
        Crig::Concurrency.run do
          verify
        end
      end
    end

    module VerifyClientDyn
      abstract def verify : Nil

      def verify_async : Channel(Crig::Concurrency::Result(Nil))
        Crig::Concurrency.run do
          verify
        end
      end
    end
  end
end
