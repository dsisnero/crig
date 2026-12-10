require "../../../spec_helper"

# The effect log (upstream `rig_cassette::effect_log`): its stable hashing, the
# canonical spellings a replay compares under, its wire round trip, its header
# rules, and the checkpoint envelope that resumes a run. Cells follow
# `crates/rig-cassette/src/effect_log/{tests.rs,log/stable_hash_tests.rs,log/canonical_args_tests.rs}`.
private alias EffectLog = Crig::Cassette::EffectLog
private alias CassetteLog = Crig::Cassette::EffectLog::Log
private alias CassetteHeader = Crig::Cassette::EffectLog::Header
private alias ProgramIdentity = Crig::Cassette::EffectLog::ProgramIdentity
private alias Kind = Crig::Effect::EffectKind
private alias EffectRecord = Crig::Effect::EffectRecord
private alias Id = Crig::Effect::EffectId
private alias Key = Crig::Effect::HandlerKey
private alias Outcome = Crig::Effect::Outcome
private alias CompletionResponse = Crig::Completion::CompletionResponse

private def custom_kind(label : String = "test", payload : String = %({"ask":1})) : Kind
  Kind.custom(label, JSON.parse(payload))
end

private def completion_request : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hi").build
end

private def answered_completion : Outcome
  Outcome.completion(
    CompletionResponse(JSON::Any).new(
      [Crig::Completion::AssistantContent.text("hi")],
      Crig::Completion::Usage.new,
      JSON.parse(%({})),
      provider: "mock",
    ),
  )
end

private def custom_record(id : UInt64, key : String = "model", payload : String = %({"n":1})) : EffectRecord
  EffectRecord.new(
    tool_output: nil,
    id: Id.from_raw(id),
    key: Key.from(key),
    kind: custom_kind,
    outcome: Outcome.custom(JSON.parse(payload)),
  )
end

private def two_records : CassetteLog
  CassetteLog.from_records([
    custom_record(1, payload: %({"n":1})),
    custom_record(2, payload: %({"n":2})),
  ])
end

describe "the effect log's stable hash" do
  # upstream `the_hash_is_independent_of_key_order`
  it "is independent of the order a map's keys were inserted in" do
    ab = JSON.parse(%({"a":1,"b":{"d":4,"c":3}}))
    ba = JSON.parse(%({"b":{"c":3,"d":4},"a":1}))

    EffectLog.stable_hash(ab).should eq(EffectLog.stable_hash(ba))
  end

  # upstream `a_struct_hashes_as_its_canonical_object`
  it "hashes a serialized struct as the object it becomes" do
    request = completion_request

    EffectLog.stable_hash(request).should eq(EffectLog.stable_hash(JSON.parse(request.to_json)))
  end
end

describe "the effect log's canonical spellings" do
  # upstream's module-doc example
  it "renames a rig-issued call id to a fixed one, in first-appearance order" do
    issued = JSON.parse(%({"local":"7ecaf57b-5bbb-4b9e-a440-63738a5939ec"}))
    renamed = EffectLog.canonical_local_ids(issued)

    renamed["local"].as_s.should eq("00000000-0000-4000-8000-000000000000")
  end

  it "renames each distinct id in the order it first appears, through nested strings" do
    first = "11111111-1111-4111-8111-111111111111"
    second = "22222222-2222-4222-8222-222222222222"
    log = JSON.parse(
      %({"a":{"local":"#{first}"},"b":"call #{second} then #{first}","c":{"local":"#{second}"}}),
    )

    renamed = EffectLog.canonical_local_ids(log)

    renamed["a"]["local"].as_s.should eq("00000000-0000-4000-8000-000000000000")
    renamed["c"]["local"].as_s.should eq("00000000-0000-4000-8000-000000000001")
    renamed["b"].as_s.should eq("call 00000000-0000-4000-8000-000000000001 then 00000000-0000-4000-8000-000000000000")
  end

  # upstream `tool_arguments_compare_in_canonical_key_order`
  it "compares tool arguments in canonical key order" do
    EffectLog.canonical_tool_args(%({"y":25,"x":17})).should eq(EffectLog.canonical_tool_args(%({"x":17,"y":25})))
    EffectLog.canonical_tool_args(%({"y":25,"x":17})).should eq(%({"x":17,"y":25}))
    EffectLog.canonical_tool_args(%({"x":17,"y":25})).should_not eq(EffectLog.canonical_tool_args(%({"x":17,"y":26})))
    EffectLog.canonical_tool_args("not json").should eq("not json")
  end
end

describe Crig::Cassette::EffectLog::Log do
  # upstream `effect_record_and_log_round_trip`
  it "round-trips a completion answer and a recorded tool failure" do
    log = CassetteLog.from_records([
      EffectRecord.new(
        tool_output: nil,
        id: Id.from_raw(1),
        key: Key.from("model"),
        kind: Kind.completion(completion_request, false),
        outcome: answered_completion,
      ),
      EffectRecord.new(
        tool_output: nil,
        id: Id.from_raw(2),
        key: Key.from("tool:add"),
        kind: Kind.tool_call("add", "{}"),
        outcome: Crig::ErrorReport.new(Crig::ErrorKind::Timeout, "slow"),
      ),
    ])

    json = log.to_json
    back = CassetteLog.from_json(json)

    back.to_json.should eq(json)
    back.size.should eq(2)
    back[0].id.should eq(Id.from_raw(1))
    back[1].key.as_str.should eq("tool:add")
    back[1].outcome.as(Crig::ErrorReport).kind.should eq(Crig::ErrorKind::Timeout)
  end

  # upstream `headers_have_no_format_and_refuse_an_unknown_key`
  it "writes a header without a format and refuses an unknown header key" do
    payload = JSON.parse(two_records.to_json)
    payload["header"].as_h.has_key?("format").should be_false

    payload["header"].as_h["format"] = JSON.parse("999")
    error = expect_raises(Crig::ProviderError) { CassetteLog.from_json(payload.to_json) }

    error.message.to_s.should contain("format")
  end

  # upstream `missing_published_output_is_unknown_not_explicitly_absent`
  it "refuses a record whose published output was omitted rather than recorded null" do
    payload = JSON.parse(two_records.to_json)
    record = payload["records"].as_a[0].as_h
    record.has_key?("tool_output").should be_true
    record["tool_output"].raw.should be_nil

    CassetteLog.from_json(payload.to_json).size.should eq(2)

    record.delete("tool_output")
    error = expect_raises(Exception) { CassetteLog.from_json(payload.to_json) }
    error.message.to_s.should contain("tool_output")
  end

  it "derives its signature from the records, in key order" do
    log = CassetteLog.from_records([
      custom_record(1, key: "model"),
      custom_record(2, key: "tool:add"),
    ])

    log.header.signature.keys.map(&.as_str).should eq(["model", "tool:add"])
  end

  it "refuses an unknown top-level key" do
    payload = JSON.parse(two_records.to_json)
    payload.as_h["turned"] = JSON.parse("1")

    error = expect_raises(Crig::ProviderError) { CassetteLog.from_json(payload.to_json) }

    error.message.to_s.should contain("turned")
  end
end

describe "the effect log's checkpoints" do
  # upstream `a_checkpoint_names_the_position_the_next_id_and_the_state`
  it "names the position, the next id and the driver's state" do
    log = two_records
    checkpoint, tail = log.checkpoint(1, JSON.parse(%({"turn":1})))

    checkpoint.format.should eq(EffectLog::CHECKPOINT_FORMAT)
    checkpoint.at.should eq(1)
    checkpoint.next.should eq(Id.from_raw(2))
    checkpoint.state["turn"].as_i.should eq(1)
    tail.size.should eq(1)
    tail[0].id.should eq(Id.from_raw(2))
    tail.header.should eq(log.header)

    restored = Crig::Cassette::EffectLog::Checkpoint(JSON::Any).from_json(checkpoint.to_json)
    restored.should eq(checkpoint)
    CassetteLog.from_checkpoint(restored, tail).size.should eq(1)

    ending, empty_tail = log.checkpoint(2, JSON::Any.new(nil))
    ending.next.should be_nil
    empty_tail.empty?.should be_true
    JSON.parse(ending.to_json).as_h.has_key?("next").should be_false
    CassetteLog.from_checkpoint(ending, empty_tail).empty?.should be_true
  end

  # upstream `a_continuation_that_does_not_follow_its_checkpoint_is_refused_by_name`
  it "refuses a continuation that does not follow its checkpoint, by name" do
    log = two_records
    checkpoint, tail = log.checkpoint(1, JSON::Any.new(nil))

    refusal = expect_raises(Crig::ProviderError) { CassetteLog.from_checkpoint(checkpoint, log) }
    refusal.report.message.should eq(
      "resume refused: the checkpoint at 1 expects record effect:2 next, the tail begins at effect:1",
    )

    empty = CassetteLog.from_records([] of EffectRecord)
    refusal = expect_raises(Crig::ProviderError) { CassetteLog.from_checkpoint(checkpoint, empty) }
    refusal.report.message.should eq(
      "resume refused: the checkpoint at 1 expects record effect:2 next, the tail is empty",
    )

    ending, _ = log.checkpoint(2, JSON::Any.new(nil))
    refusal = expect_raises(Crig::ProviderError) { CassetteLog.from_checkpoint(ending, tail) }
    refusal.report.message.should eq(
      "resume refused: the checkpoint at 2 ends the log, the tail begins at effect:2",
    )

    old = Crig::Cassette::EffectLog::Checkpoint(JSON::Any).new(1, JSON::Any.new(nil), 3_u32, Id.from_raw(2))
    refusal = expect_raises(Crig::ProviderError) { CassetteLog.from_checkpoint(old, tail) }
    refusal.report.message.should eq(
      "resume refused: the checkpoint is format 3, this rig reads format 6",
    )
  end
end

describe "a program identity" do
  # upstream `program_identity_is_per_scope_and_absent_by_default`
  it "is per scope, and absent from a header without one" do
    bare = JSON.parse(CassetteHeader.default.to_json)
    bare.as_h.has_key?("programs").should be_false

    recorder = Crig::Cassette::EffectLog::Recorder.new
    required = Crig::Effect::EffectRow.new
    required.insert(Key.from("golden/model:default"), Crig::Effect::EffectFamily::Completion)
    recorder.set_program_identity("golden/run#0", ProgramIdentity.new(required, 7_u64))

    restored = CassetteHeader.from_json(recorder.header.to_json)

    restored.programs["golden/run#0"].policy.should eq(7)
    restored.programs["golden/run#0"].required.keys.map(&.as_str).should eq(["golden/model:default"])
  end
end
