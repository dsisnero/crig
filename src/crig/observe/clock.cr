module Crig
  module Observe
    # A host-owned monotonic clock: what a sink stamps `Observation#at` from.
    # The port reads no clock itself; a spec supplies a counter.
    abstract class Clock
      # Elapsed time since the clock's origin.
      abstract def elapsed : Time::Span
    end
  end
end
