require "json"
require "./adapter_analysis"
require "./adapter_event"

module Crig
  module Observe
    # One fact about a provider operation, independently of its effect record
    # (upstream `observe::adapter::AdapterObservation`, #2502).
    #
    # `operation` is the caller-owned identity of a logical operation within one
    # execution — correlation, never a runtime handle — and `attempt` is the
    # one-based HTTP send ordinal, absent only when the context can no longer
    # assign one. `host_attempt` is the host's own dispatch attempt, which is
    # independent of the send ordinal: a dispatch may send more than once.
    struct AdapterObservation
      getter operation : String
      getter attempt : UInt64?
      getter host_attempt : UInt64?
      getter event : AdapterEvent
      # Scrubbed volatile diagnostics, which a comparison strips.
      getter analysis : AdapterAnalysis?

      def initialize(
        @operation : String,
        @event : AdapterEvent,
        @attempt : UInt64? = nil,
        @host_attempt : UInt64? = nil,
        @analysis : AdapterAnalysis? = nil,
      )
      end

      def to_json(json : JSON::Builder) : Nil
        json.object do
          json.field "operation", @operation
          if attempt = @attempt
            json.field "attempt", attempt
          end
          if host_attempt = @host_attempt
            json.field "host_attempt", host_attempt
          end
          json.field "event" { @event.to_json(json) }
          if analysis = @analysis
            json.field "analysis" { analysis.to_json(json) }
          end
        end
      end

      def self.new(pull : JSON::PullParser) : self
        value = JSON::Any.new(pull).as_h
        operation = value["operation"]?.try(&.as_s?)
        raise Crig::ProviderError.response("An adapter observation requires its operation") if operation.nil?

        event = value["event"]?
        raise Crig::ProviderError.response("An adapter observation requires its event") if event.nil?

        new(
          operation,
          AdapterEvent.from_json(event.to_json),
          attempt: value["attempt"]?.try(&.as_i64?).try(&.to_u64),
          host_attempt: value["host_attempt"]?.try(&.as_i64?).try(&.to_u64),
          analysis: value["analysis"]?.try { |entry| AdapterAnalysis.from_json(entry.to_json) },
        )
      end

      def ==(other : self) : Bool
        @operation == other.operation && @attempt == other.attempt &&
          @host_attempt == other.host_attempt && @event.to_json == other.event.to_json &&
          @analysis == other.analysis
      end
    end
  end
end
