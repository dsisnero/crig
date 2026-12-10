require "../../spec_helper"

# One recorded exchange: the effect, who served it, and the answer (upstream
# `effect::EffectRecord`, #2538). Three wire rules come from its attributes:
# `tool_output` is a required key (`null` records "nothing published"; omission
# is rejected), the transcript/parent/scope are omitted when absent, and the
# outcome is serde's externally tagged `Result` — `{"Ok": …}` / `{"Err": …}`.
private alias EffectRecord = Crig::Effect::EffectRecord
private alias EffectKind = Crig::Effect::EffectKind
private alias EffectId = Crig::Effect::EffectId
private alias HandlerKey = Crig::Effect::HandlerKey
private alias ToolResultContext = Crig::Tool::ToolResultContext

private def a_kind : EffectKind
  EffectKind.tool_call("add", %({"a":1}))
end

private def a_key : HandlerKey
  HandlerKey.from("tool:add")
end

describe "a tool result context" do
  it "is its slot document, with no wrapper" do
    context = ToolResultContext.new({"sum" => JSON.parse("3"), "label" => JSON.parse(%("ok"))})

    context.to_json.should eq(%({"label":"ok","sum":3}))
  end

  it "reads its slots back, keeping the keys in order" do
    restored = ToolResultContext.from_json(%({"sum":3,"label":"ok"}))

    restored.slots.keys.should eq(["label", "sum"])
    restored.get(JSON::Any, "label").should eq(JSON.parse(%("ok")))
    restored.to_json.should eq(%({"label":"ok","sum":3}))
  end

  it "decodes a typed slot, and refuses one that is not there" do
    context = ToolResultContext.from_json(%({"total":3}))

    context.get(Int64, "total").should eq(3_i64)
    context.get(Int64, "missing").should be_nil
    expect_raises(Exception) do
      context.get(Int64, "total").as(Int64) # a slot read as the wrong type
      context.get(String, "total")
    end
  end
end

private struct PublishedTotal
  include JSON::Serializable

  getter total : Int64

  def initialize(@total : Int64)
  end
end

private struct InboundSecret
  include JSON::Serializable

  getter secret : String

  def initialize(@secret : String)
  end
end

describe "a tool context's result snapshot" do
  it "carries the published metadata only, never the inbound values" do
    context = Crig::Tool::ToolContext.new
    context.insert(InboundSecret.new("token"))
    context.insert_result(PublishedTotal.new(3))

    snapshot = context.result_context
    snapshot.slots.size.should eq(1)
    snapshot.slots.values.first.should eq(JSON.parse(%({"total":3})))
    snapshot.to_json.should_not contain("token")
  end

  it "is empty when the execution published nothing" do
    Crig::Tool::ToolContext.new.result_context.slots.should be_empty
  end
end

describe "an effect record" do
  it "writes the required keys, the outcome arm and nothing else" do
    record = EffectRecord.new(
      tool_output: nil,
      id: EffectId.from_raw(7_u64),
      key: a_key,
      kind: a_kind,
      outcome: Crig::Effect::Outcome.custom(JSON.parse(%({"ok":true}))),
    )

    record.to_json.should eq(
      %({"tool_output":null,"id":7,"key":"tool:add",) +
      %("kind":{"effect":"tool_call","name":"add","args":"{\\"a\\":1}"},) +
      %("outcome":{"Ok":{"outcome":"custom","payload":{"ok":true}}}}),
    )
  end

  it "records a failure as the error arm" do
    record = EffectRecord.new(
      tool_output: ToolResultContext.new({"sum" => JSON.parse("3")}),
      id: EffectId.from_raw(8_u64),
      key: a_key,
      kind: a_kind,
      outcome: Crig::ErrorReport.new(Crig::ErrorKind::Provider, "boom"),
    )

    payload = JSON.parse(record.to_json)
    payload["tool_output"].should eq(JSON.parse(%({"sum":3})))
    payload["outcome"].as_h.keys.should eq(["Err"])
    payload["outcome"]["Err"]["message"].as_s.should eq("boom")
  end

  it "refuses a record whose tool_output key is missing" do
    # Omission cannot establish whether an older recorder lost output, so only an
    # explicit `null` means "nothing published".
    expect_raises(Exception) do
      EffectRecord.from_json(
        %({"id":7,"key":"tool:add",) +
        %("kind":{"effect":"tool_call","name":"add","args":"{}"},) +
        %("outcome":{"Ok":{"outcome":"custom","payload":1}}}),
      )
    end
  end

  it "reads every field back, including a kept transcript and a parent" do
    # A stream that stopped early leaves its part open, which is what a kept
    # transcript may record: `Transcript` reads back through `parse_prefix`.
    transcript = Crig::Streaming::Transcript.from_json(
      %([{"item":"event","value":{"event":"start","part":0,"kind":"text"}},) +
      %({"item":"event","value":{"event":"text","part":0,"text":"hi"}}]),
    )

    root = EffectRecord.new(
      tool_output: nil,
      id: EffectId.from_raw(1_u64),
      key: a_key,
      kind: a_kind,
      outcome: Crig::Effect::Outcome.custom(JSON.parse("1")),
    )
    nested = EffectRecord.new(
      tool_output: ToolResultContext.new({"total" => JSON.parse("3")}),
      id: EffectId.from_raw(2_u64),
      key: a_key,
      kind: a_kind,
      outcome: Crig::Effect::Outcome.custom(JSON.parse("null")),
      events: transcript,
      stream_origin: Crig::Completion::Origin.new("test.api", "origin-provider", "origin-model"),
      parent: root.id,
      scope: "run-1",
    )

    restored = EffectRecord.from_json(nested.to_json)
    restored.id.should eq(nested.id)
    restored.key.should eq(nested.key)
    restored.kind.to_json.should eq(nested.kind.to_json)
    restored.tool_output.try(&.slots.keys).should eq(["total"])
    restored.events.try(&.size).should eq(2)
    # Who a kept stream's reply was from travels with its items, before them.
    restored.stream_origin.try(&.provider).should eq("origin-provider")
    restored.parent.should eq(root.id)
    restored.scope.should eq("run-1")
    restored.outcome.should be_a(Crig::Effect::Outcome)
    restored.to_json.should eq(nested.to_json)

    # A root dispatch omits all three optional keys.
    root_payload = JSON.parse(root.to_json).as_h
    root_payload.has_key?("events").should be_false
    root_payload.has_key?("stream_origin").should be_false
    root_payload.has_key?("parent").should be_false
    root_payload.has_key?("scope").should be_false
    EffectRecord.from_json(root.to_json).events.should be_nil
  end
end
