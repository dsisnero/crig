require "../effect/effect_family"
require "../effect/effect_id"
require "../effect/handler_key"

module Crig
  module Observe
    # What an observation is about (upstream `observe::Subject`, #2502). Every
    # field is optional because facts exist before an effect has an id (a gate
    # decides a pending intent) and some have no effect at all (a run ending).
    # Correlation never depends on a runtime handle: `scope` is the program's
    # stored id, `order` the driver's dispatch order, `effect`/`parent` the
    # record's ids.
    struct Subject
      # The program scope (the run or agent), as the record names it.
      getter scope : String?
      # The driver's dispatch order for the effect, when it has one; stable
      # before an id is issued, so a pre-dispatch decision correlates.
      getter order : UInt64?
      # The effect's id once issued.
      getter effect : Crig::Effect::EffectId?
      # The dispatch this one was made from, when a handler made it.
      getter parent : Crig::Effect::EffectId?
      # The key the effect is routed to.
      getter key : Crig::Effect::HandlerKey?
      # The family of the effect, when known.
      getter family : Crig::Effect::EffectFamily?

      def initialize(
        @scope : String? = nil,
        @order : UInt64? = nil,
        @effect : Crig::Effect::EffectId? = nil,
        @parent : Crig::Effect::EffectId? = nil,
        @key : Crig::Effect::HandlerKey? = nil,
        @family : Crig::Effect::EffectFamily? = nil,
      )
      end

      # A subject with nothing but a scope: a run-level fact.
      def self.scoped(scope : String) : self
        new(scope: scope)
      end

      def to_json(json : JSON::Builder) : Nil
        json.object do
          if scope = @scope
            json.field "scope", scope
          end
          if order = @order
            json.field "order", order
          end
          if effect = @effect
            json.field "effect" { effect.to_json(json) }
          end
          if parent = @parent
            json.field "parent" { parent.to_json(json) }
          end
          if key = @key
            json.field "key" { key.to_json(json) }
          end
          if family = @family
            json.field "family" { family.to_json(json) }
          end
        end
      end

      def self.new(pull : JSON::PullParser) : self
        value = JSON::Any.new(pull).as_h
        new(
          scope: value["scope"]?.try(&.as_s?),
          order: value["order"]?.try(&.as_i64?).try(&.to_u64),
          effect: value["effect"]?.try { |entry| Crig::Effect::EffectId.from_raw(entry.as_i64.to_u64) },
          parent: value["parent"]?.try { |entry| Crig::Effect::EffectId.from_raw(entry.as_i64.to_u64) },
          key: value["key"]?.try { |entry| Crig::Effect::HandlerKey.from(entry.as_s) },
          family: value["family"]?.try { |entry| Crig::Effect::EffectFamily.from_json(entry.to_json) },
        )
      end

      def ==(other : self) : Bool
        @scope == other.scope && @order == other.order && @effect == other.effect &&
          @parent == other.parent && @key == other.key && @family == other.family
      end

      def hash(hasher)
        {@scope, @order, @effect, @parent, @key, @family}.hash(hasher)
      end
    end
  end
end
