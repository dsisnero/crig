require "./delivery_kind"
require "./effect_id"

module Crig
  module Effect
    # One delivery a scheduled consumer observed (upstream `effect::Delivery`,
    # #2538). Entries are ordered by visibility, independently of dispatch ids
    # and handler completion order.
    struct Delivery
      # The schedule pass in which the consumer observed this delivery. Pass
      # numbers group deliveries; they are not wall-clock timestamps.
      getter batch : UInt64
      # The effect whose state became visible.
      getter id : EffectId
      # The visible transition.
      getter kind : DeliveryKind

      def initialize(@batch : UInt64, @id : EffectId, @kind : DeliveryKind)
      end

      def to_json(json : JSON::Builder) : Nil
        json.object do
          json.field "batch", @batch
          json.field "id", @id
          json.field "kind" { @kind.to_json(json) }
        end
      end

      def self.new(pull : JSON::PullParser) : self
        value = JSON::Any.new(pull).as_h
        batch = value["batch"]?.try(&.as_i64?) || raise "Delivery requires a batch"
        id = value["id"]?.try(&.as_i64?) || raise "Delivery requires an effect id"
        kind = value["kind"] || raise "Delivery requires a kind"
        new(batch.to_u64, EffectId.from_raw(id.to_u64), DeliveryKind.from_json(kind.to_json))
      end
    end
  end
end
