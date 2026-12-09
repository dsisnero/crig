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
    # `analysis` is scrubbed volatile diagnostics, which a comparison strips.
    struct AdapterObservation
      include JSON::Serializable

      getter operation : String
      @[JSON::Field(emit_null: false)]
      getter attempt : UInt64?
      @[JSON::Field(emit_null: false)]
      getter host_attempt : UInt64?
      getter event : AdapterEvent
      @[JSON::Field(emit_null: false)]
      getter analysis : AdapterAnalysis?

      def initialize(
        @operation : String,
        @event : AdapterEvent,
        @attempt : UInt64? = nil,
        @host_attempt : UInt64? = nil,
        @analysis : AdapterAnalysis? = nil,
      )
      end

      # Events compare on their canonical wire form, not on their object
      # identity: two readers of one payload are the same fact.
      def ==(other : self) : Bool
        @operation == other.operation && @attempt == other.attempt &&
          @host_attempt == other.host_attempt && @event.to_json == other.event.to_json &&
          @analysis == other.analysis
      end
    end
  end
end
