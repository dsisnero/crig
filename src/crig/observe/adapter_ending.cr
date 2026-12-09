require "json"
require "../error_kind"
require "../provider_error"
require "../completion/stored_object"
require "./adapter_error_boundary"

module Crig
  module Observe
    # How a provider attempt closed, distinct from a run's ending (upstream
    # `observe::adapter::AdapterEnding`, #2502). Tagged `ending`.
    struct AdapterEnding
      enum Kind
        # The request produced a decoded response.
        Decoded
        # The request failed; provider payloads stay in the error report.
        Error
        # A provider terminal record was decoded from the stream.
        Terminal
        # Transport EOF without a provider terminal record.
        Eof
        # EOF left an undelimited SSE event; the bytes are never retained.
        PartialFrame
        # The future or stream was dropped before its boundary closed.
        Dropped
      end

      getter kind : Kind
      # `Error`: the known boundary before error conversion erases transport
      # subtypes.
      getter boundary : AdapterErrorBoundary?
      # `Error`: the stable error classification, and the HTTP status the
      # failure reported (written as null when it reported none).
      getter error_kind : String?
      getter status : Int32?
      # `Error`: retryability under the existing policy, not a decision to retry.
      getter? retryable : Bool
      # `Eof`/`PartialFrame`: complete frames delivered, excluding
      # provider-recognized analysis-only frames.
      getter after : Int32?
      # `PartialFrame`: raw bytes since the last blank event delimiter.
      getter byte_count : Int32?

      def initialize(
        @kind : Kind,
        @boundary : AdapterErrorBoundary? = nil,
        @error_kind : String? = nil,
        @status : Int32? = nil,
        @retryable : Bool = false,
        @after : Int32? = nil,
        @byte_count : Int32? = nil,
      )
      end

      # The request produced a decoded response.
      def self.decoded : self
        new(Kind::Decoded)
      end

      # A failure, with the boundary that was known before the error was
      # converted and the classification it carries.
      def self.error(boundary : AdapterErrorBoundary, kind : String, status : Int32? = nil, retryable : Bool = false) : self
        new(Kind::Error, boundary: boundary, error_kind: kind, status: status, retryable: retryable)
      end

      # A provider terminal record was decoded from the stream.
      def self.terminal : self
        new(Kind::Terminal)
      end

      # The ending a failure states, in this vocabulary: the boundary it was
      # known at before conversion, the classification's stable code, the status
      # it arrived under, and whether the policy says a retry may succeed. A
      # failure that is not a provider error states the port's `internal` code.
      def self.for(error : Exception) : self
        case error
        when Crig::ProviderError
          error(
            boundary: error.boundary,
            kind: error.kind.code,
            status: error.provider_response_status,
            retryable: error.retryable?,
          )
        else
          error(
            boundary: AdapterErrorBoundary::Unknown,
            kind: Crig::ErrorKind::Internal.code,
            retryable: false,
          )
        end
      end

      # Transport EOF after `frames` complete frames.
      def self.eof(frames : Int32) : self
        new(Kind::Eof, after: frames)
      end

      # EOF left an undelimited SSE event: `byte_count` raw bytes after
      # `frames` complete ones.
      def self.partial_frame(byte_count : Int32, frames : Int32) : self
        new(Kind::PartialFrame, after: frames, byte_count: byte_count)
      end

      # The attempt was dropped before its boundary closed.
      def self.dropped : self
        new(Kind::Dropped)
      end

      def to_wire : String
        case @kind
        in .decoded?       then "decoded"
        in .error?         then "error"
        in .terminal?      then "terminal"
        in .eof?           then "eof"
        in .partial_frame? then "partial_frame"
        in .dropped?       then "dropped"
        end
      end

      def to_json(json : JSON::Builder) : Nil
        json.object do
          json.field "ending", to_wire
          case @kind
          in .error?
            if boundary = @boundary
              json.field "boundary" { boundary.to_json(json) }
            end
            if kind = @error_kind
              json.field "kind", kind
            end
            # Written even when the failure reported no status, as upstream's
            # `Option<u16>` without a skip does.
            json.field "status", @status
            json.field "retryable", @retryable
          in .eof?
            if frames = @after
              json.field "after", frames
            end
          in .partial_frame?
            if count = @byte_count
              json.field "byte_count", count
            end
            if frames = @after
              json.field "after", frames
            end
          in .decoded?, .terminal?, .dropped?
            # The tag is the whole ending.
          end
        end
      end

      # The fields are read from their own tokens (`StoredObject`), and the tag
      # may appear anywhere in the object.
      def self.new(pull : JSON::PullParser) : self
        object = Crig::Completion::StoredObject.new(pull)
        tag = object.string?("ending")
        raise Crig::ProviderError.response("An adapter ending requires its ending tag") if tag.nil?

        case tag
        when "decoded"  then decoded
        when "terminal" then terminal
        when "dropped"  then dropped
        when "eof"      then eof(required_int(object, "after"))
        when "partial_frame"
          partial_frame(required_int(object, "byte_count"), required_int(object, "after"))
        when "error"
          boundary = object.raw("boundary")
          raise Crig::ProviderError.response("A failed ending requires its boundary") if boundary.nil?

          error(
            boundary: AdapterErrorBoundary.from_json(boundary),
            kind: required_string(object, "kind"),
            status: required_int(object, "status"),
            retryable: object.raw("retryable") == "true",
          )
        else
          raise JSON::ParseException.new("Unknown adapter ending: #{tag.inspect}", 0, 0)
        end
      end

      private def self.required_int(object : Crig::Completion::StoredObject, key : String) : Int32
        found = object.raw(key)
        raise Crig::ProviderError.response("An adapter ending requires #{key}") if found.nil?

        found.to_i32? || raise Crig::ProviderError.response("An adapter ending requires #{key} as a number")
      end

      private def self.required_string(object : Crig::Completion::StoredObject, key : String) : String
        found = object.string?(key)
        raise Crig::ProviderError.response("An adapter ending requires #{key}") if found.nil?

        found
      end
    end
  end
end
