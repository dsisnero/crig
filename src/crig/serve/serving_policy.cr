require "json"

module Crig
  module Serve
    # The driver's queue capacities and per-handler ordering policy (upstream
    # `serve::ServingPolicy`, #2538), retained as data so a recording and its
    # replay agree about how many commands and events a run held.
    struct ServingPolicy
      include JSON::Serializable

      # Commands the driver buffers, bus-wide, before a dispatch parks at its
      # send stage until the driver drains. The bound holds across every
      # dispatcher and every dispatch; the caller of a dispatch is never
      # blocked.
      getter command_capacity : Int32
      # Driver delivery queue capacity. The agent's consumer queue is bounded;
      # the ECS runtime uses at least one shared slot plus one sender-reserved
      # slot. Source-internal buffers and collection work limits are separate.
      getter stream_capacity : Int32
      # Serves one command at a time per key in arrival order when true;
      # otherwise permits concurrent execution.
      #
      # A serial handler must not dispatch to its own key and await the result,
      # which would deadlock. A driver rejects the detectable cases as request
      # errors; use another key or concurrent serving for nested calls.
      getter? serial_per_handler : Bool

      def initialize(
        @command_capacity : Int32 = 16,
        @stream_capacity : Int32 = 64,
        @serial_per_handler : Bool = false,
      )
      end

      # The policy a driver starts from.
      def self.default : self
        new
      end
    end
  end
end
