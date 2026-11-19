require "../../spec_helper"

# The bus's delivery vocabulary (upstream `effect::EffectId` and
# `effect::Delivery`/`DeliveryKind`, #2538). None of it dispatches: an id names one
# dispatch, and a delivery says what a scheduled consumer saw of it.
private alias EffectId = Crig::Effect::EffectId
private alias Delivery = Crig::Effect::Delivery
private alias DeliveryKind = Crig::Effect::DeliveryKind

describe "the effect id" do
  # upstream `effect_id_is_transparent_and_ordered`
  it "is transparent and ordered" do
    id = EffectId.from_raw(7_u64)

    JSON.parse(id.to_json).as_i64.should eq(7)
    (EffectId.from_raw(1_u64) < EffectId.from_raw(2_u64)).should be_true
    id.to_s.should eq("effect:7")
    id.as_u64.should eq(7)
    EffectId.from_json("7").should eq(id)
  end
end

describe "a delivery" do
  it "names the pass, the effect and what became visible" do
    delivery = Delivery.new(
      batch: 3_u64,
      id: EffectId.from_raw(7_u64),
      kind: DeliveryKind.outcome,
    )

    delivery.batch.should eq(3)
    delivery.id.should eq(EffectId.from_raw(7_u64))
    delivery.kind.kind.outcome?.should be_true
  end

  # upstream's tagged `DeliveryKind`: `delivery` is the tag, the variants are
  # snake_case, and only a stream carries a payload.
  it "writes each visible transition in the wire shape the protocol states" do
    Delivery.new(batch: 1_u64, id: EffectId.from_raw(2_u64), kind: DeliveryKind.outcome)
      .to_json
      .should eq(%({"batch":1,"id":2,"kind":{"delivery":"outcome"}}))

    Delivery.new(batch: 1_u64, id: EffectId.from_raw(2_u64), kind: DeliveryKind.cancelled)
      .to_json
      .should eq(%({"batch":1,"id":2,"kind":{"delivery":"cancelled"}}))

    Delivery.new(batch: 1_u64, id: EffectId.from_raw(2_u64), kind: DeliveryKind.stream(3))
      .to_json
      .should eq(%({"batch":1,"id":2,"kind":{"delivery":"stream","items":3}}))
  end

  it "reads the same shapes back" do
    delivery = Delivery.from_json(%({"batch":4,"id":9,"kind":{"delivery":"stream","items":12}}))

    delivery.batch.should eq(4)
    delivery.id.should eq(EffectId.from_raw(9_u64))
    delivery.kind.kind.stream?.should be_true
    delivery.kind.items.should eq(12)
  end
end
