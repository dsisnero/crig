require "json"
require "./action"

module Crig
  module Observe
    # A host-defined action (upstream `observe::HostAction`, #2502): a named,
    # JSON-typed fact a host policy emits through `Action.host`. The kind is
    # declared once per type, so a trace names every host fact and a consumer
    # reads it back.
    module HostAction
      # Declare the fact's stable kind and generate the two directions. A type
      # includes this module and states `host_kind "app/approval"`.
      macro host_kind(name)
        KIND = {{ name }}

        # This fact as a host action.
        def host_action : Crig::Observe::Action
          Crig::Observe::Action.host(KIND, JSON.parse(to_json))
        end

        # This fact back out of a host action of its own kind, or nil.
        def self.from_action(action : Crig::Observe::Action) : self?
          return unless action.kind.host? && action.host_kind == KIND

          payload = action.payload
          return unless payload

          from_json(payload.to_json)
        end
      end
    end
  end
end
