require "json"

module Crig
  module Effect
    # A host's own effect (upstream `effect::CustomEffect`, #2538): a declared kind
    # label, a declared answer type, and a wire form.
    #
    # **How a host states one in this port.** Upstream's trait carries a
    # `const KIND: &'static str` and a `type Answer`, and `family::Custom<E>` binds
    # them. Crystal has neither associated types nor abstract class-level methods,
    # so an effect *includes this marker* and states the same three things as class
    # methods and a serializer:
    #
    # ```
    # class AskUser
    #   include Crig::Effect::CustomEffect
    #
    #   def self.kind : String # the label it dispatches under
    #     "app:ask_user"
    #   end
    #
    #   def self.decode_answer(payload : JSON::Any) : Object # what it answers
    #     payload["text"].as_s
    #   end
    #
    #   def to_json(json : JSON::Builder) : Nil # its request document
    #     json.object { json.field "prompt", @prompt }
    #   end
    # end
    # ```
    #
    # `Family::Custom.wrap` and `Family::Custom.unwrap` are the two directions; the
    # `kind` a handler's `FamilyDescriptor.custom(label)` advertises must match
    # `self.kind`. Including the marker is the declaration: a class that skips one
    # of the three fails where it is wrapped or unwrapped, which is a compile-time
    # contract rather than a runtime trait check.
    module CustomEffect
    end
  end
end
