require "./family_descriptor"
require "./handler_key"

module Crig
  module Effect
    # What a handler advertises about itself (upstream
    # `effect::HandlerDescriptor`, #2538): the key it is registered under, the
    # family it serves with that family's metadata, and the interceptor names a
    # replay validates its layer stack against.
    struct HandlerDescriptor
      # The key the handler is registered under.
      getter key : HandlerKey
      # The family and its advertised metadata.
      getter family : FamilyDescriptor
      # Interceptor names in outermost-first order; empty for a handler without
      # layers.
      getter layers : Array(String)

      def initialize(@key : HandlerKey, @family : FamilyDescriptor, @layers : Array(String) = [] of String)
      end
    end
  end
end
