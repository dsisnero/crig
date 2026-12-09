require "../completion/stored_object"
require "./adapter_ending"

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
        # A request is about to be sent.
        Started
        # The transport returned response headers.
        Response
        # The body reached EOF, independently of any provider terminal verdict.
        TransportEof
        # The owning request boundary closed this attempt.
        Finished
        # A complete transport frame could not be decoded; the driver may continue.
        Corrupt
        # The context cannot assign another unique send ordinal.
        IdentityExhausted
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
      # `Started`: the HTTP method and the provider-declared route template,
      # never a credential-bearing URI.
      getter method : String?
      getter route : String?
      # `Response`: the actual HTTP response status, successful ones included.
      getter http_status : Int32?
      # `TransportEof`: complete frames delivered, and the undelimited SSE bytes
      # left at EOF (zero means no partial frame).
      getter after : Int32?
      getter partial_bytes : Int32?
      # `Finished`: how the attempt closed.
      getter ending : AdapterEnding?
      # `Corrupt`: the one-based frame ordinal that could not be decoded.
      getter frame : Int32?

      private def initialize(
        @kind : Kind,
        @verdict : AdapterVerdict? = nil,
        @response_id : String? = nil,
        @usage : AdapterUsage? = nil,
        @code : String? = nil,
        @status : String? = nil,
        @message : String? = nil,
        @method : String? = nil,
        @route : String? = nil,
        @http_status : Int32? = nil,
        @after : Int32? = nil,
        @partial_bytes : Int32? = nil,
        @ending : AdapterEnding? = nil,
        @frame : Int32? = nil,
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

      # A request is about to be sent: the HTTP method and a credential-free
      # route template.
      def self.started(method : String, route : String) : self
        new(Kind::Started, method: method, route: route)
      end

      # The transport returned response headers.
      def self.response(status : Int32) : self
        new(Kind::Response, http_status: status)
      end

      # The body reached EOF after `frames` complete frames, with `partial`
      # undelimited SSE bytes left over.
      def self.transport_eof(frames : Int32, partial : Int32) : self
        new(Kind::TransportEof, after: frames, partial_bytes: partial)
      end

      # The owning request boundary closed this attempt.
      def self.finished(ending : AdapterEnding) : self
        new(Kind::Finished, ending: ending)
      end

      # A complete transport frame could not be decoded.
      def self.corrupt(frame : Int32) : self
        new(Kind::Corrupt, frame: frame)
      end

      # The context cannot assign another unique send ordinal.
      def self.identity_exhausted : self
        new(Kind::IdentityExhausted)
      end

      # The event's tag on the wire (upstream's
      # `#[serde(tag = "event", rename_all = "snake_case")]`).
      def to_wire : String
        case @kind
        in .provider?           then "provider"
        in .usage?              then "usage"
        in .error_envelope?     then "error_envelope"
        in .started?            then "started"
        in .response?           then "response"
        in .transport_eof?      then "transport_eof"
        in .finished?           then "finished"
        in .corrupt?            then "corrupt"
        in .identity_exhausted? then "identity_exhausted"
        end
      end

      def to_json(json : JSON::Builder) : Nil
        json.object do
          json.field "event", to_wire
          write_event_fields(json)
        end
      end

      private def write_event_fields(json : JSON::Builder) : Nil
        case @kind
        in .started?            then write_started(json)
        in .response?           then write_response(json)
        in .transport_eof?      then write_transport_eof(json)
        in .finished?           then write_finished(json)
        in .corrupt?            then write_corrupt(json)
        in .provider?           then write_provider(json)
        in .usage?              then write_usage(json)
        in .error_envelope?     then write_error_envelope(json)
        in .identity_exhausted? then nil # The tag is the whole event.
        end
      end

      private def write_started(json : JSON::Builder) : Nil
        if method = @method
          json.field "method", method
        end
        if route = @route
          json.field "route", route
        end
      end

      private def write_response(json : JSON::Builder) : Nil
        if status = @http_status
          json.field "status", status
        end
      end

      private def write_transport_eof(json : JSON::Builder) : Nil
        if frames = @after
          json.field "after", frames
        end
        if partial = @partial_bytes
          json.field "partial_bytes", partial
        end
      end

      private def write_finished(json : JSON::Builder) : Nil
        if ending = @ending
          json.field "ending" { ending.to_json(json) }
        end
      end

      private def write_corrupt(json : JSON::Builder) : Nil
        if frame = @frame
          json.field "frame", frame
        end
      end

      private def write_provider(json : JSON::Builder) : Nil
        if verdict = @verdict
          json.field "verdict" { verdict.to_json(json) }
        end
        if response_id = @response_id
          json.field "response_id", response_id
        end
      end

      private def write_usage(json : JSON::Builder) : Nil
        if usage = @usage
          json.field "usage" { usage.to_json(json) }
        end
      end

      private def write_error_envelope(json : JSON::Builder) : Nil
        if code = @code
          json.field "code", code
        end
        if status = @status
          json.field "status", status
        end
        if message = @message
          json.field "message", message
        end
      end

      # Each field is read from its own token (`StoredObject`), so a usage count
      # past the signed range survives the event layer; the tag may appear
      # anywhere in the object.
      def self.new(pull : JSON::PullParser) : self
        object = Crig::Completion::StoredObject.new(pull)
        tag = object.string?("event")
        raise Crig::ProviderError.response("An adapter event requires its event tag") if tag.nil?

        case tag
        when "started"
          started(required_string(object, "method"), required_string(object, "route"))
        when "response"
          response(required_int(object, "status"))
        when "transport_eof"
          transport_eof(required_int(object, "after"), required_int(object, "partial_bytes"))
        when "corrupt"
          corrupt(required_int(object, "frame"))
        when "identity_exhausted"
          identity_exhausted
        when "finished"       then read_finished(object)
        when "provider"       then read_provider(object)
        when "usage"          then read_usage(object)
        when "error_envelope" then read_error_envelope(object)
        else
          raise JSON::ParseException.new("Unknown adapter event: #{tag.inspect}", 0, 0)
        end
      end

      private def self.read_finished(object : Crig::Completion::StoredObject) : self
        finished(AdapterEnding.from_json(required_raw(object, "ending")))
      end

      private def self.read_provider(object : Crig::Completion::StoredObject) : self
        provider(
          AdapterVerdict.from_json(required_raw(object, "verdict")),
          object.string?("response_id"),
        )
      end

      private def self.read_usage(object : Crig::Completion::StoredObject) : self
        usage(AdapterUsage.from_json(required_raw(object, "usage")))
      end

      private def self.read_error_envelope(object : Crig::Completion::StoredObject) : self
        error_envelope(
          code: object.string?("code"),
          status: object.string?("status"),
          message: object.string?("message"),
        )
      end

      private def self.required_raw(object : Crig::Completion::StoredObject, key : String) : String
        found = object.raw(key)
        raise Crig::ProviderError.response("An adapter event requires #{key}") if found.nil?

        found
      end

      private def self.required_int(object : Crig::Completion::StoredObject, key : String) : Int32
        found = object.raw(key)
        raise Crig::ProviderError.response("An adapter event requires #{key}") if found.nil?

        found.to_i32? || raise Crig::ProviderError.response("An adapter event requires #{key} as a number")
      end

      private def self.required_string(object : Crig::Completion::StoredObject, key : String) : String
        found = object.string?(key)
        raise Crig::ProviderError.response("An adapter event requires #{key}") if found.nil?

        found
      end
    end
  end
end
