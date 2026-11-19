require "./observation"

module Crig
  module Observe
    # Where observations go: the seam a driver and a host emit through. A
    # witness may be shared, so it must never block the caller.
    module Witness
      abstract def observe(observation : Observation) : Nil
    end
  end
end
