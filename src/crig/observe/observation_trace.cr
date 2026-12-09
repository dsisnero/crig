require "json"
require "../completion/stored_object"
require "./observation"

module Crig
  module Observe
    # The serializable trace a sink produces: the analysis artifact (upstream
    # `observe::ObservationTrace`, #2502).
    struct ObservationTrace
      # The sink's declared session, when it has one (a run's scope, a trial id).
      # Lineage, not semantics.
      getter session : String?
      # The facts, in sequence.
      getter observations : Array(Observation)
      # Facts discarded because sink capacity was reached. Nonzero means the
      # trace is incomplete.
      getter dropped : UInt64
      # Whether the sink was told the session finished normally.
      getter? finalized : Bool

      def initialize(
        @observations : Array(Observation) = [] of Observation,
        @session : String? = nil,
        @dropped : UInt64 = 0_u64,
        @finalized : Bool = false,
      )
      end

      # Whether every fact the session produced is here.
      def complete? : Bool
        @dropped == 0
      end

      def to_json(json : JSON::Builder) : Nil
        json.object do
          if session = @session
            json.field "session", session
          end
          json.field "observations" { json.array { @observations.each(&.to_json(json)) } }
          json.field "dropped", @dropped
          json.field "finalized", @finalized
        end
      end

      # The observations, session, drop count and finalization read from their
      # own tokens (`StoredObject`), so a stored trace holds every value the
      # observation held — a full-width usage count included.
      def self.new(pull : JSON::PullParser) : self
        object = Crig::Completion::StoredObject.new(pull)
        raw = object.raw("observations")
        observations =
          if raw.nil? || raw == "null"
            [] of Observation
          else
            Array(Observation).from_json(raw)
          end

        new(
          observations,
          session: object.string?("session"),
          dropped: object.raw("dropped").try(&.to_u64?) || 0_u64,
          finalized: object.raw("finalized") == "true",
        )
      end

      def ==(other : self) : Bool
        @session == other.session && @observations == other.observations &&
          @dropped == other.dropped && finalized? == other.finalized?
      end
    end
  end
end
