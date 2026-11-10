require "tracing"
require "./descriptor"
require "./mode"

module Crig
  module Wire
    # What the driver knows about a call before its first frame
    # (upstream #2538). Reference semantics preserve the instrumentation an
    # operation writes through upstream's `&mut Call` for the driver's use.
    class Call
      # What the wire says about itself.
      getter wire : Descriptor
      # How the reply arrives.
      getter mode : Mode
      # The span the call runs under, when instrumented. A unary call sends
      # under it and a stream decodes under it.
      getter span : Tracing::Span?

      def initialize(@wire : Descriptor, @mode : Mode, @span : Tracing::Span? = nil)
      end

      # Run the call under `span`.
      def instrument(span : Tracing::Span) : Nil
        @span = span
      end
    end
  end
end
