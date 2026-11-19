require "./mode"
require "../observe/adapter_context"

module Crig
  module Wire
    # What the driver tells a transport about one send (upstream
    # `driver::Exchange`, #2538): how the reply is read, and — when the caller
    # observed the call — the context an observing transport records the attempt
    # under. A transport that observes nothing ignores the context.
    class Exchange
      # How the reply is read.
      getter mode : Mode
      # The observation context this send is recorded under, when the call was
      # observed.
      getter observation : Crig::Observe::AdapterContext?

      def initialize(@mode : Mode, @observation : Crig::Observe::AdapterContext? = nil)
      end
    end
  end
end
