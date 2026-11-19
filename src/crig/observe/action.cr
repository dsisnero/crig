require "json"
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

      def self.new(pull : JSON::PullParser) : self
        value = JSON::Any.new(pull).as_h
        tag = value["action"]?.try(&.as_s?)
        raise Crig::ProviderError.response("An observation action requires its action tag") if tag.nil?

        # The variants whose whole payload is one reason share a table, so the
        # dispatch states which reasons are interchangeable instead of repeating
        # their reader.
        if reasoned = REASON_ACTIONS[tag]?
          return new(reasoned, reason: required_reason(value, "reason"))
        end

        case tag
        when "adapter"
          observation = value["observation"]?
          raise Crig::ProviderError.response("An adapter action requires its observation") if observation.nil?

          adapter(AdapterObservation.from_json(observation.to_json))
        when "released"         then released
        when "issued"           then issued
        when "ended"            then ended(required_reason(value, "ending"))
        when "landed"           then read_landed(value)
        when "replaced"         then read_replaced(value)
        when "stream_truncated" then read_truncated(value)
        when "host"             then read_host(value)
        else
          raise Crig::ProviderError.response("Unknown observation action: #{tag.inspect}")
        end
      end

      private def self.read_landed(value : Hash(String, JSON::Any)) : self
        outcome = value["outcome"]?
        raise Crig::ProviderError.response("A landed action requires its outcome") if outcome.nil?

        landed(OutcomeSummary.from_json(outcome.to_json))
      end

      private def self.read_replaced(value : Hash(String, JSON::Any)) : self
        recorded = value["recorded"]?
        consumed = value["consumed"]?
        raise Crig::ProviderError.response("A replaced action requires both summaries") if recorded.nil? || consumed.nil?

        replaced(OutcomeSummary.from_json(recorded.to_json), OutcomeSummary.from_json(consumed.to_json))
      end

      private def self.read_truncated(value : Hash(String, JSON::Any)) : self
        delivered = value["delivered"]?.try(&.as_i?)
        raise Crig::ProviderError.response("A truncated stream requires its delivered count") if delivered.nil?

        stream_truncated(
          delivered,
          (value["tail"]?.try(&.as_a?) || [] of JSON::Any).map(&.as_s),
          (value["errors"]?.try(&.as_a?) || [] of JSON::Any).map { |entry| Reason.from_json(entry.to_json) },
        )
      end

      private def self.read_host(value : Hash(String, JSON::Any)) : self
        kind = value["kind"]?.try(&.as_s?)
        raise Crig::ProviderError.response("A host action requires its kind") if kind.nil?

        payload = value["payload"]?
        raise Crig::ProviderError.response("A host action requires its payload") if payload.nil?

        host(kind, payload)
      end

      private def self.required_reason(value : Hash(String, JSON::Any), key : String) : Reason
        found = value[key]?
        raise Crig::ProviderError.response("An observation action requires #{key}") if found.nil?

        Reason.from_json(found.to_json)
      end
    end

    # Maximum serialized truncation-tail size enforced by
    # `Action.stream_truncated`.
    LARGEST_PAYLOAD_BYTES = 64 * 1024
  end
end
