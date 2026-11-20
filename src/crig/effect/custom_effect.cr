require "json"

module Crig
  module Effect
    # A host's own effect (upstream `effect::CustomEffect`, #2538): a declared kind
    # label and a declared answer type, with the request's own wire form.
    #
    # Upstream's trait carries `const KIND: &'static str` and `type Answer`, and
    # `family::Custom<E>` binds the pair. This module states the same pair with the
    # primitives Crystal does have: **include it with the answer as its type
    # argument**, and override `self.kind`:
    #
    # ```
    # struct AskUser
    #   include Crig::Effect::CustomEffect(Reply) # what the handler answers
    #
    #   def self.kind : String # the label it dispatches under
    #     "app:ask_user"
    #   end
    #
    #   def to_json(json : JSON::Builder) : Nil # its request document
    #     json.object { json.field "prompt", @prompt }
    #   end
    # end
    # ```
    #
    # `include` extends the class with `decode_answer`, which reads the declared
    # answer out of an `Outcome::Custom` payload — `Answer.from_json`, which every
    # `JSON::Serializable` type and Crystal's own `String`/`Int…` already answer —
    # and returns it **as `Answer`**, so a caller of `Family::Custom.unwrap` gets the
    # host's type, not a cast. `self.kind` must be overridden: the default raises
    # `NotImplementedError` naming the class, so a host that forgets the label fails
    # where it dispatches instead of serving under an empty one.
    #
    # The label a handler's `FamilyDescriptor.custom(label)` advertises must match
    # `self.kind` — the same rule upstream states between `CustomEffect::KIND` and
    # `FamilyDescriptor::Custom`.
    module CustomEffect(Answer)
      macro included
        extend ClassMethods({{ Answer }})
      end

      # The class-level half `include` adds: the label and the answer decode.
      module ClassMethods(Answer)
        # The label this effect dispatches under; a host overrides it.
        def kind : String
          raise NotImplementedError.new(
            "#{self} is a custom effect and must state the label it dispatches under (`self.kind`)",
          )
        end

        # The answer the handler gives, decoded from an `Outcome::Custom` payload.
        def decode_answer(payload : JSON::Any) : Answer
          Answer.from_json(payload.to_json)
        end
      end
    end
  end
end
