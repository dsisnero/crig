require "json"
require "../completion/stored_object"
require "./reason"
require "./outcome_summary"
require "./adapter_observation"

module Crig
  module Observe
    # The fact (upstream `observe::Action`, #2502). Every variant carries its own
    # before/after data or reason; a host adds its own through `Action.host`.
    #
    # `Adapter` carries the provider-boundary fact (`AdapterObservation`), which
    # a projector emits beside the attempt value it also keeps.
    struct Action
      enum Kind
        Adapter
        Held
        Released
        Denied
        Issued
        Refused
        Landed
        StreamTruncated
        Replaced
        Cancelled
        Ended
        Host
      end

      getter kind : Kind
      # `Held`/`Denied`/`Refused`/`Cancelled`: why.
      getter reason : Reason?
      # `Ended`: how the program ended.
      getter ending : Reason?
      # `Landed`: the outcome, in brief.
      getter landed : OutcomeSummary?
      # `Replaced`: what the record holds, and what the consumer received.
      getter recorded : OutcomeSummary?
      getter consumed : OutcomeSummary?
      # `StreamTruncated`: items the consumer had received, the last items seen
      # (bounded), and the error items seen.
      getter delivered : Int32?
      getter tail : Array(String)?
      getter errors : Array(Reason)?
      # `Host`: the host action's declared kind and its payload.
      getter host_kind : String?
      getter payload : JSON::Any?
      # `Adapter`: the provider-boundary fact.
      getter adapter : AdapterObservation?

      def initialize(
        @kind : Kind,
        @reason : Reason? = nil,
        @ending : Reason? = nil,
        @landed : OutcomeSummary? = nil,
        @recorded : OutcomeSummary? = nil,
        @consumed : OutcomeSummary? = nil,
        @delivered : Int32? = nil,
        @tail : Array(String)? = nil,
        @errors : Array(Reason)? = nil,
        @host_kind : String? = nil,
        @payload : JSON::Any? = nil,
        @adapter : AdapterObservation? = nil,
      )
      end

      # A provider-boundary fact.
      def self.adapter(observation : AdapterObservation) : self
        new(Kind::Adapter, adapter: observation)
      end

      # A pending intent was held before dispatch.
      def self.held(reason : Reason) : self
        new(Kind::Held, reason: reason)
      end

      # A held intent was released to dispatch.
      def self.released : self
        new(Kind::Released)
      end

      # An intent was denied before any handler served it.
      def self.denied(reason : Reason) : self
        new(Kind::Denied, reason: reason)
      end

      # The driver took an intent: the id it issued.
      def self.issued : self
        new(Kind::Issued)
      end

      # The driver refused an intent before any handler: no record.
      def self.refused(reason : Reason) : self
        new(Kind::Refused, reason: reason)
      end

      # An outcome landed and the record closed.
      def self.landed(outcome : OutcomeSummary) : self
        new(Kind::Landed, landed: outcome)
      end

      # A truncation observation whose tail is cut from the front until it fits
      # `LARGEST_PAYLOAD_BYTES`; the delivered count and the errors are kept.
      def self.stream_truncated(delivered : Int32, tail : Array(String), errors : Array(Reason)) : self
        trimmed = tail.dup
        while !trimmed.empty? && trimmed.to_json.bytesize > LARGEST_PAYLOAD_BYTES
          trimmed.shift
        end
        new(Kind::StreamTruncated, delivered: delivered, tail: trimmed, errors: errors)
      end

      # An answer was replaced after the record closed.
      def self.replaced(recorded : OutcomeSummary, consumed : OutcomeSummary) : self
        new(Kind::Replaced, recorded: recorded, consumed: consumed)
      end

      # An in-flight dispatch was cancelled.
      def self.cancelled(reason : Reason) : self
        new(Kind::Cancelled, reason: reason)
      end

      # A program ended.
      def self.ended(ending : Reason) : self
        new(Kind::Ended, ending: ending)
      end

      # A host policy's own fact, named by its kind and carried as its payload.
      def self.host(kind : String, payload : JSON::Any) : self
        new(Kind::Host, host_kind: kind, payload: payload)
      end

      # The variants that carry nothing but a reason, by their wire tag.
      private REASON_ACTIONS = {
        "held"      => Kind::Held,
        "denied"    => Kind::Denied,
        "refused"   => Kind::Refused,
        "cancelled" => Kind::Cancelled,
      }

      def to_wire : String
        case @kind
        in .adapter?          then "adapter"
        in .held?             then "held"
        in .released?         then "released"
        in .denied?           then "denied"
        in .issued?           then "issued"
        in .refused?          then "refused"
        in .landed?           then "landed"
        in .stream_truncated? then "stream_truncated"
        in .replaced?         then "replaced"
        in .cancelled?        then "cancelled"
        in .ended?            then "ended"
        in .host?             then "host"
        end
      end

      def to_json(json : JSON::Builder) : Nil
        json.object do
          json.field "action", to_wire
          if adapter = @adapter
            json.field "observation" { adapter.to_json(json) }
          end
          if reason = @reason
            json.field "reason" { reason.to_json(json) }
          end
          if ending = @ending
            json.field "ending" { ending.to_json(json) }
          end
          if landed = @landed
            json.field "outcome" { landed.to_json(json) }
          end
          if recorded = @recorded
            json.field "recorded" { recorded.to_json(json) }
          end
          if consumed = @consumed
            json.field "consumed" { consumed.to_json(json) }
          end
          if delivered = @delivered
            json.field "delivered", delivered
          end
          if tail = @tail
            json.field "tail" { json.array { tail.each { |entry| json.string(entry) } } }
          end
          if errors = @errors
            json.field "errors" { json.array { errors.each(&.to_json(json)) } }
          end
          if host_kind = @host_kind
            json.field "kind", host_kind
          end
          if payload = @payload
            json.field "payload" { payload.to_json(json) }
          end
        end
      end

      # The tag names the variant; its payload fields are read from their own
      # tokens (`StoredObject`), so an adapter fact's usage snapshots and
      # summaries keep full-width counts. The tag may appear anywhere.
      def self.new(pull : JSON::PullParser) : self
        object = Crig::Completion::StoredObject.new(pull)
        tag = object.string?("action")
        raise Crig::ProviderError.response("An observation action requires its action tag") if tag.nil?

        # The variants whose whole payload is one reason share a table, so the
        # dispatch states which reasons are interchangeable instead of repeating
        # their reader.
        if reasoned = REASON_ACTIONS[tag]?
          return new(reasoned, reason: required_reason(object, "reason"))
        end

        case tag
        when "adapter"
          observation = object.raw("observation")
          raise Crig::ProviderError.response("An adapter action requires its observation") if observation.nil?

          adapter(AdapterObservation.from_json(observation))
        when "released"         then released
        when "issued"           then issued
        when "ended"            then ended(required_reason(object, "ending"))
        when "landed"           then read_landed(object)
        when "replaced"         then read_replaced(object)
        when "stream_truncated" then read_truncated(object)
        when "host"             then read_host(object)
        else
          raise Crig::ProviderError.response("Unknown observation action: #{tag.inspect}")
        end
      end

      private def self.read_landed(object : Crig::Completion::StoredObject) : self
        landed(OutcomeSummary.from_json(required_raw(object, "outcome", "A landed action requires its outcome")))
      end

      private def self.read_replaced(object : Crig::Completion::StoredObject) : self
        recorded = object.raw("recorded")
        consumed = object.raw("consumed")
        if recorded.nil? || consumed.nil?
          raise Crig::ProviderError.response("A replaced action requires both summaries")
        end

        replaced(OutcomeSummary.from_json(recorded), OutcomeSummary.from_json(consumed))
      end

      private def self.read_truncated(object : Crig::Completion::StoredObject) : self
        delivered = object.raw("delivered").try(&.to_i32?)
        raise Crig::ProviderError.response("A truncated stream requires its delivered count") if delivered.nil?

        stream_truncated(
          delivered,
          read_strings(object, "tail"),
          read_reasons(object, "errors"),
        )
      end

      private def self.read_host(object : Crig::Completion::StoredObject) : self
        kind = object.string?("kind")
        raise Crig::ProviderError.response("A host action requires its kind") if kind.nil?

        payload = object.raw("payload")
        raise Crig::ProviderError.response("A host action requires its payload") if payload.nil?

        host(kind, JSON.parse(payload))
      end

      private def self.required_raw(
        object : Crig::Completion::StoredObject,
        key : String,
        error : String,
      ) : String
        found = object.raw(key)
        raise Crig::ProviderError.response(error) if found.nil?

        found
      end

      private def self.required_reason(object : Crig::Completion::StoredObject, key : String) : Reason
        Reason.from_json(required_raw(object, key, "An observation action requires #{key}"))
      end

      # A string array read from its own token, empty when absent.
      private def self.read_strings(object : Crig::Completion::StoredObject, key : String) : Array(String)
        raw = object.raw(key)
        return [] of String if raw.nil? || raw == "null"

        Array(String).from_json(raw)
      end

      # A reason array read from its own token, empty when absent.
      private def self.read_reasons(object : Crig::Completion::StoredObject, key : String) : Array(Reason)
        raw = object.raw(key)
        return [] of Reason if raw.nil? || raw == "null"

        Array(Reason).from_json(raw)
      end
    end

    # Maximum serialized truncation-tail size enforced by
    # `Action.stream_truncated`.
    LARGEST_PAYLOAD_BYTES = 64 * 1024
  end
end
