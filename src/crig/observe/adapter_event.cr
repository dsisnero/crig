module Crig
  module Observe
    # One fact a projector took off a payload (upstream
    # `observe::adapter::AdapterEvent`, #2502). The port carries the events a
    # projector can produce — the provider's verdict, a usage snapshot and an
    # error envelope — as one value with a kind and optional payloads.
    struct AdapterEvent
      enum Kind
        # The provider's verdict and selected model.
        Provider
        # Provider-reported usage for this attempt. A cumulative snapshot:
        # replace an earlier one, never sum them.
        Usage
        # A provider error envelope, including one carried under HTTP 200.
        ErrorEnvelope
      end

      getter kind : Kind
      # The provider's verdict, for a `Provider` event.
      getter verdict : AdapterVerdict?
      # The provider response id a `Provider` event names, when it names one.
      getter response_id : String?
      # The usage snapshot, for a `Usage` event.
      getter usage : AdapterUsage?
      # A scrubbed envelope code, for an `ErrorEnvelope` event.
      getter code : String?
      # A scrubbed envelope status kind, for an `ErrorEnvelope` event.
      getter status : String?
      # A scrubbed envelope message, for an `ErrorEnvelope` event.
      getter message : String?

      private def initialize(
        @kind : Kind,
        @verdict : AdapterVerdict? = nil,
        @response_id : String? = nil,
        @usage : AdapterUsage? = nil,
        @code : String? = nil,
        @status : String? = nil,
        @message : String? = nil,
      )
      end

      # The provider's verdict, with the response id it accompanied.
      def self.provider(verdict : AdapterVerdict, response_id : String? = nil) : self
        new(Kind::Provider, verdict: verdict, response_id: response_id)
      end

      # A cumulative usage snapshot.
      def self.usage(usage : AdapterUsage) : self
        new(Kind::Usage, usage: usage)
      end

      # A provider error envelope; the caller scrubs each field.
      def self.error_envelope(
        code : String? = nil,
        status : String? = nil,
        message : String? = nil,
      ) : self
        new(Kind::ErrorEnvelope, code: code, status: status, message: message)
      end
    end
  end
end
