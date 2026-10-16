require "./mode"

module Crig
  module Wire
    # What the driver tells a transport about one send (upstream
    # `driver::Exchange`, #2538): how the reply is read. The observing
    # transport's observation context is not ported yet.
    class Exchange
      # How the reply is read.
      getter mode : Mode

      def initialize(@mode : Mode)
      end
    end
  end
end
