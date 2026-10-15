module Crig
  # The shared wire model (upstream #2538, #2617): one typed decoder and one
  # fold per wire, with transport separated from decode. This file holds the
  # classification vocabulary; the decoder/fold/transport model is built on it.
  module Wire
    # One classified wire frame (upstream #2617, #2258).
    struct WireEvent(T)
      enum Kind
        # The frame carries a discriminator this client models and its payload
        # decoded fully.
        Known
        # Valid JSON not recognized by this classifier.
        Unknown
        # Invalid JSON or a recognized frame that failed typed decoding.
        Corrupt
      end

      getter kind : Kind
      # The decoded event, when `Known`.
      getter known : T?
      # The unmodeled discriminator, when `Unknown`.
      getter event_type : String?
      # The raw payload kept for passthrough (never for warning logs).
      getter payload : Streaming::UnknownPayload?
      getter error : JSON::ParseException?

      def initialize(
        @kind : Kind,
        @known : T? = nil,
        @event_type : String? = nil,
        @payload : Streaming::UnknownPayload? = nil,
        @error : JSON::ParseException? = nil,
      )
      end

      def self.known(event : T) : self
        new(Kind::Known, known: event)
      end

      def self.unknown(event_type : String, value : Streaming::UnknownPayload) : self
        new(Kind::Unknown, event_type: event_type, payload: value)
      end

      def self.corrupt(error : JSON::ParseException) : self
        new(Kind::Corrupt, error: error)
      end

      # An event a typed transport (an SDK event stream, a gRPC stream)
      # reported that this client does not model.
      def self.unrecognized(event_type : String, detail : String) : self
        unknown(event_type, Streaming::UnknownPayload.new(JSON::Any.new(detail)))
      end

      # A modeled event a typed transport failed to decode.
      def self.malformed(message : String) : self
        corrupt(JSON::ParseException.new(message, 0, 0))
      end

      # Map the `Known` payload, preserving the classification. `Unknown` and
      # `Corrupt` pass through untouched, so policy stays with the driver.
      def map(&block : T -> U) : WireEvent(U) forall U
        case @kind
        in .known?
          WireEvent(U).known(block.call(@known.as(T)))
        in .unknown?
          WireEvent(U).unknown(@event_type || "", @payload.as(Streaming::UnknownPayload))
        in .corrupt?
          WireEvent(U).corrupt(@error.as(JSON::ParseException))
        end
      end
    end
  end
end
