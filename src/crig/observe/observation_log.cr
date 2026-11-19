require "json"
require "./clock"
require "./observation_trace"
require "./witness"

module Crig
  module Observe
    # The bounded in-memory sink, in one of two shapes (upstream
    # `observe::ObservationLog`, #2502). A capture (`with_capacity`, the
    # default) keeps the first `capacity` facts and counts the rest as dropped:
    # the trace is a complete prefix or says how much of the session it missed,
    # which is what a comparison wants. A ring keeps the *last* `capacity` facts
    # and counts what it let go: a long-running host always sees its recent
    # past. Either way `#drain` takes what is kept and starts over, so a host
    # that exports periodically never fills up.
    class ObservationLog
      include Witness

      # The facts kept so far, the next sequence position, what was dropped, and
      # whether the session was told it finished.
      private class State
        property session : String?
        property next_seq : UInt64
        property dropped : UInt64
        property? finalized : Bool

        def initialize
          @session = nil
          @next_seq = 0_u64
          @dropped = 0_u64
          @finalized = false
          @observations = [] of Observation
        end

        def observations : Array(Observation)
          @observations
        end

        def force_observations(value : Array(Observation)) : Nil
          @observations = value
        end
      end

      @state : State
      @lock : Mutex
      @capacity : Int32
      @ring : Bool
      @clock : Clock?

      private def initialize(@capacity : Int32, @ring : Bool)
        @state = State.new
        @lock = Mutex.new
        @clock = nil
      end

      # A capture keeping the first `capacity` facts; later ones are counted as
      # dropped.
      def self.with_capacity(capacity : Int32) : self
        new(capacity, false)
      end

      # The default sink: a capture at `DEFAULT_CAPACITY`.
      def self.new : self
        new(DEFAULT_CAPACITY, false)
      end

      # Keeps the last `capacity` facts and counts evictions as dropped. A
      # capacity of zero is raised to one: a ring of nothing would keep every
      # fact and count it dropped.
      def self.ring(capacity : Int32) : self
        new(capacity < 1 ? 1 : capacity, true)
      end

      # Stamp every fact with `clock`'s elapsed time.
      def with_clock(clock : Clock) : self
        @clock = clock
        self
      end

      # Name the session the trace belongs to.
      def with_session(session : String) : self
        @lock.synchronize { @state.session = session }
        self
      end

      # The session finished normally: later readers know the trace is not a
      # partial artifact of a killed process. A later fact reopens it.
      def finalize : Nil
        @lock.synchronize { @state.finalized = true }
      end

      # Take the kept facts and start over: the session name and the sequence
      # continue, the kept facts and the dropped count reset.
      def drain : ObservationTrace
        @lock.synchronize do
          state = @state
          trace = ObservationTrace.new(
            state.observations.dup,
            session: state.session,
            dropped: state.dropped,
            finalized: state.finalized?,
          )
          state.force_observations([] of Observation)
          state.dropped = 0_u64
          trace
        end
      end

      # The facts so far.
      def trace : ObservationTrace
        @lock.synchronize do
          ObservationTrace.new(
            @state.observations.dup,
            session: @state.session,
            dropped: @state.dropped,
            finalized: @state.finalized?,
          )
        end
      end

      # How many facts are kept.
      def len : Int32
        @lock.synchronize { @state.observations.size }
      end

      # Whether no facts are currently retained.
      def empty? : Bool
        len == 0
      end

      def observe(observation : Observation) : Nil
        at = @clock.try(&.elapsed)
        @lock.synchronize do
          state = @state
          state.finalized = false
          observation.seq = state.next_seq
          state.next_seq += 1_u64
          if state.observations.size >= @capacity
            state.dropped += 1_u64
            return unless @ring

            state.observations.shift
          end
          observation.at = at
          state.observations << observation
        end
      end
    end

    # The default capacity of an `ObservationLog`.
    DEFAULT_CAPACITY = 65_536
  end
end
