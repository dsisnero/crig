require "../../../spec_helper"

# The effect-log replayer (upstream `EffectLogReplayer`): it answers a dispatch
# from the log, validates the incoming request against the recorded one, keeps
# the recorded handler family beneath the application's layers, and refuses
# what the log cannot answer. Cells follow
# `crates/rig-cassette/src/effect_log/tests.rs`.
private alias EffectLog = Crig::Cassette::EffectLog
private alias CassetteLog = Crig::Cassette::EffectLog::Log
private alias CassetteHeader = Crig::Cassette::EffectLog::Header
private alias ProgramIdentity = Crig::Cassette::EffectLog::ProgramIdentity
private alias Recorder = Crig::Cassette::EffectLog::Recorder
private alias Replayer = Crig::Cassette::EffectLog::Replayer
private alias RequestCheck = Crig::Cassette::EffectLog::RequestCheck
private alias ReplayRefusals = Crig::Cassette::EffectLog::ReplayRefusals
private alias RecordedStreamError = Crig::Cassette::EffectLog::RecordedStreamError
private alias Kind = Crig::Effect::EffectKind
private alias EffectRecord = Crig::Effect::EffectRecord
private alias Id = Crig::Effect::EffectId
private alias Key = Crig::Effect::HandlerKey
private alias Outcome = Crig::Effect::Outcome
private alias Family = Crig::Effect::EffectFamily
private alias Row = Crig::Effect::EffectRow
private alias Dispatch = Crig::Serve::Dispatch
private alias CompletionResponse = Crig::Completion::CompletionResponse

private def completion_request : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hi").build
end

private def completion_answer : Outcome
  Outcome.completion(
    CompletionResponse(JSON::Any).new(
      [Crig::Completion::AssistantContent.text("ok")],
      Crig::Completion::Usage.new,
      JSON.parse(%({})),
      provider: "test",
    ),
  )
end

private def custom_kind(label : String = "test", payload : String = %({"ask":1})) : Kind
  Kind.custom(label, JSON.parse(payload))
end

private def two_records : CassetteLog
  CassetteLog.from_records([
    EffectRecord.new(
      tool_output: nil,
      id: Id.from_raw(1),
      key: Key.from("model"),
      kind: custom_kind,
      outcome: Outcome.custom(JSON.parse(%({"n":1}))),
    ),
    EffectRecord.new(
      tool_output: nil,
      id: Id.from_raw(2),
      key: Key.from("model"),
      kind: custom_kind,
      outcome: Outcome.custom(JSON.parse(%({"n":2}))),
    ),
  ])
end

describe Replayer do
  # upstream `replay_keeps_recorded_model_semantics_even_when_it_has_records`
  it "keeps the recorded model family and advertises no layers" do
    log = CassetteLog.from_records([
      EffectRecord.new(
        tool_output: nil,
        id: Id.from_raw(1),
        key: Key.from("model"),
        kind: Kind.completion(completion_request, false),
        outcome: completion_answer,
      ),
      EffectRecord.new(
        tool_output: nil,
        id: Id.from_raw(2),
        key: Key.from("model"),
        kind: Kind.completion(completion_request, false),
        outcome: completion_answer,
      ),
    ])
    capabilities = Crig::Completion::ProviderCapabilities.new.with_native_output_tool_composition(true)
    family = Crig::Effect::FamilyDescriptor.completion(
      Crig::Completion::ModelRef.new("composing-model"),
      capabilities,
    )
    log.header.signature = Row.of(log.records.map { |record| {record.key, record.kind.family} })
    key = log.records[0].key
    log.header.handlers << Crig::Effect::HandlerDescriptor.new(key, family, ["ApplicationLayer"])

    restored = CassetteLog.from_json(log.to_json)

    [Replayer.for_key(restored, key), Replayer.for_key_by_id(restored, key)].each do |replayer|
      replayer.descriptor.family.to_json.should eq(family.to_json)
      replayer.descriptor.layers.should be_empty
    end
  end

  # upstream `replay_registers_all_scope_requirements_and_rejects_conflicts`
  it "registers every scope's requirements and refuses a scope whose descriptor is missing" do
    log = CassetteLog.from_records([] of EffectRecord)
    {"one" => ["shared", "first"], "two" => ["shared", "second"]}.each do |scope, keys|
      required = Row.new
      keys.each do |key_name|
        required.insert_if_absent(Key.from(key_name), Family::Memory)
        unless log.header.handlers.any? { |handler| handler.key.as_str == key_name }
          log.header.handlers << Crig::Effect::HandlerDescriptor.new(
            Key.from(key_name),
            Crig::Effect::FamilyDescriptor.memory,
          )
        end
      end
      log.header.programs[scope] = ProgramIdentity.new(required, 0_u64)
    end

    Replayer.for_log_by_id(log).size.should eq(3)

    missing = CassetteLog.new(log.header.copy, log.records.dup)
    missing.header.handlers.reject! { |descriptor| descriptor.key.as_str == "second" }
    refusal = expect_raises(Crig::ProviderError) { Replayer.for_log_by_id(missing) }
    refusal.report.message.should contain("second")
    refusal.report.message.should contain("two")
    refusal.report.message.should contain("descriptor")

    conflicting = Row.new
    conflicting.insert_if_absent(Key.from("shared"), Family::Retrieve)
    log.header.programs["conflicting"] = ProgramIdentity.new(conflicting, 0_u64)
    refusal = expect_raises(Crig::ProviderError) { Replayer.check_header(log) }
    refusal.report.message.should contain("shared")
  end

  # upstream `a_key_the_handler_table_names_is_described_without_records_or_a_row_entry`
  it "describes a key from the handler table, and refuses a key nothing describes" do
    log = CassetteLog.from_records([] of EffectRecord)
    family = Crig::Effect::FamilyDescriptor.custom("corpus:note")
    log.header.handlers << Crig::Effect::HandlerDescriptor.new(
      Key.from("host/note"),
      family,
      ["DenyAllLayer"],
    )

    replayer = Replayer.for_key(log, Key.from("host/note"))

    replayer.descriptor.key.as_str.should eq("host/note")
    replayer.descriptor.family.family.should eq(Family::Custom)
    replayer.descriptor.family.to_json.should eq(family.to_json)
    replayer.descriptor.layers.should be_empty

    refused = expect_raises(Crig::ProviderError) { Replayer.for_key(log, Key.from("host/other")) }
    refused.report.kind.should eq(Crig::ErrorKind::HandlerUnavailable)
    refused.report.message.should contain("`host/other`")
  end

  # upstream `hash_mode_refuses_by_the_hash_pair_and_payload_mode_by_the_pointer`
  it "answers a recorded request, refusing a changed one by hash pair or by pointer" do
    log = two_records
    key = Key.from("model")
    other = custom_kind(payload: %({"changed":true}))

    {RequestCheck::Payload, RequestCheck::Hash}.each do |check|
      replayer = Replayer.for_key(log, key).checking(check)
      replayer.check.should eq(check)
      answer = replayer.serve(custom_kind, Dispatch.new(Id.from_raw(9), false)).into_outcome
      answer.as(Outcome).to_json.should eq(Outcome.custom(JSON.parse(%({"n":1}))).to_json)
    end

    hashed = Replayer.for_key(log, key).checking(RequestCheck::Hash)
    report = hashed.serve(other, Dispatch.new(Id.from_raw(9), false)).into_outcome.as(Crig::ErrorReport)
    report.kind.should eq(Crig::ErrorKind::Divergence)
    recorded_hash = EffectLog.stable_hash(custom_kind)
    arrived_hash = EffectLog.stable_hash(other)
    report.message.ends_with?(
      "hash 0x#{recorded_hash.to_s(16).rjust(16, '0')} was recorded, 0x#{arrived_hash.to_s(16).rjust(16, '0')} arrived",
    ).should be_true

    by_payload = Replayer.for_key(log, key)
    report = by_payload.serve(other, Dispatch.new(Id.from_raw(9), false)).into_outcome.as(Crig::ErrorReport)
    report.message.should contain("payload")
    report.message.should_not contain("hash ")
  end

  it "signals a generated refusal to a delivery scheduler, never a recorded outcome" do
    log = two_records
    refusals = ReplayRefusals.new
    replayer = Replayer.for_key(log, Key.from("model")).reporting_refusals(refusals)

    accepted = replayer.serve(custom_kind, Dispatch.new(Id.from_raw(9), false)).into_outcome
    accepted.should be_a(Outcome)
    refusals.take.should be_nil

    replayer.serve(custom_kind(payload: %({"changed":true})), Dispatch.new(Id.from_raw(9), false))
    refusals.take.try(&.kind).should eq(Crig::ErrorKind::Divergence)
    refusals.take.should be_nil
  end

  # upstream `positional_replay_preserves_recorded_order_when_ids_were_reserved_earlier`
  it "keeps recorded order positionally, and answers by id when asked to" do
    recorder = Recorder.new
    key = Key.from("ordered")
    kind = ->(label : String) { custom_kind("ordered", %("#{label}")) }
    # Dispatch futures reserve A=1, B=2, but the executor serves B first.
    [{2_u64, "B"}, {1_u64, "A"}].each do |(raw, label)|
      id = Id.from_raw(raw)
      recorder.begin(id, key, kind.call(label), Crig::Serve::Origin.default)
      recorder.resolve(id, Outcome.custom(JSON.parse(%("#{label}"))))
    end
    log = recorder.log
    log.records.map(&.id).should eq([Id.from_raw(2), Id.from_raw(1)])

    positional = Replayer.for_key(log, key)
    [{10_u64, "B"}, {11_u64, "A"}].each do |(raw, label)|
      answer = positional.serve(kind.call(label), Dispatch.new(Id.from_raw(raw), false)).into_outcome
      answer.as(Outcome).to_json.should eq(Outcome.custom(JSON.parse(%("#{label}"))).to_json)
    end

    by_id = Replayer.for_key_by_id(log, key)
    [{1_u64, "A"}, {2_u64, "B"}].each do |(raw, label)|
      answer = by_id.serve(kind.call(label), Dispatch.new(Id.from_raw(raw), false)).into_outcome
      answer.as(Outcome).to_json.should eq(Outcome.custom(JSON.parse(%("#{label}"))).to_json)
    end
  end

  it "refuses a dispatch the log has no record for, in order or by id" do
    log = CassetteLog.from_records([
      EffectRecord.new(
        tool_output: nil,
        id: Id.from_raw(1),
        key: Key.from("model"),
        kind: custom_kind,
        outcome: Outcome.custom(JSON.parse("1")),
      ),
    ])

    positional = Replayer.for_key(log, Key.from("model"))
    positional.serve(custom_kind, Dispatch.new(Id.from_raw(9), false)).into_outcome.should be_a(Outcome)
    report = positional.serve(custom_kind, Dispatch.new(Id.from_raw(9), false)).into_outcome.as(Crig::ErrorReport)
    report.message.should eq(
      "replay divergence: `model` received a dispatch after its log ran out",
    )

    by_id = Replayer.for_key_by_id(log, Key.from("model"))
    report = by_id.serve(custom_kind, Dispatch.new(Id.from_raw(9), false)).into_outcome.as(Crig::ErrorReport)
    report.message.should eq(
      "replay divergence: `model` received a dispatch as effect:9, and the log has no record of that id",
    )
  end

  it "replays a kept stream as its origin, items, errors and response" do
    transcript = Crig::Streaming::Transcript.from_json(
      %([{"item":"event","value":{"event":"start","part":0,"kind":"text"}},) +
      %({"item":"event","value":{"event":"text","part":0,"text":"hi"}}]),
    )
    record = EffectRecord.new(
      tool_output: nil,
      id: Id.from_raw(4),
      key: Key.from("model"),
      kind: Kind.completion(completion_request, true),
      outcome: completion_answer,
      events: transcript,
      stream_origin: Crig::Completion::Origin.new("test.api", "mock", "model"),
    )
    log = CassetteLog.from_records([record])
    log.header.stream_errors[record.id] = [
      RecordedStreamError.new(2, Crig::ErrorReport.new(Crig::ErrorKind::Response, "late error")),
    ]
    replayer = Replayer.for_key(log, Key.from("model"))

    reply = replayer.serve(record.kind, Dispatch.new(Id.from_raw(4), true))
    reply.stream?.should be_true

    relays = [] of Crig::Streaming::Relayed
    failure = nil.as(Crig::ErrorReport?)
    begin
      reply.consume do |stream|
        loop do
          item = stream.next
          break if item.is_a?(Iterator::Stop)

          relays << item
        end
      end
    rescue error : Crig::ProviderError
      failure = error.report
    end

    relays[0].kind.origin?.should be_true
    relays[0].origin.try(&.provider).should eq("mock")
    relays[1].kind.item?.should be_true
    relays[1].item.try(&.event).try(&.part_kind).should eq(Crig::Streaming::PartKind::Text)
    relays[2].item.try(&.event).try(&.text).should eq("hi")
    # The recorded response is the stream's terminal, emitted before the error a
    # later item carried.
    relays[3].kind.done?.should be_true
    failure.try(&.message).should eq("late error")
  end

  it "replays a stream's recorded failure as its ending when no item carried it" do
    transcript = Crig::Streaming::Transcript.from_json(
      %([{"item":"event","value":{"event":"start","part":0,"kind":"text"}},) +
      %({"item":"event","value":{"event":"text","part":0,"text":"hi"}}]),
    )
    record = EffectRecord.new(
      tool_output: nil,
      id: Id.from_raw(5),
      key: Key.from("model"),
      kind: Kind.completion(completion_request, true),
      outcome: Crig::ErrorReport.new(Crig::ErrorKind::Provider, "cut short"),
      events: transcript,
    )
    reply = Replayer.for_key(CassetteLog.from_records([record]), Key.from("model"))
      .serve(record.kind, Dispatch.new(Id.from_raw(5), true))

    failure = nil.as(Crig::ErrorReport?)
    begin
      reply.consume do |stream|
        loop do
          break if stream.next.is_a?(Iterator::Stop)
        end
      end
    rescue error : Crig::ProviderError
      failure = error.report
    end

    failure.try(&.message).should eq("cut short")
  end

  it "publishes a recorded tool output into the dispatch's slot, and refuses without one" do
    output = Crig::Tool::ToolResultContext.new({"total" => JSON.parse("3")})
    record = EffectRecord.new(
      tool_output: output,
      id: Id.from_raw(6),
      key: Key.from("tool:add"),
      kind: Kind.tool_call("add", %({"x":1})),
      outcome: Outcome.tool_result(Crig::Tool::ToolResult.success(Crig::Tool::ToolOutput.text("ok"))),
    )
    log = CassetteLog.from_records([record])

    without_slot = Replayer.for_key(log, Key.from("tool:add"))
      .serve(record.kind, Dispatch.new(Id.from_raw(6), false)).into_outcome
    without_slot.as(Crig::ErrorReport).message.should eq(
      "replay divergence: replay requires a tool-result publication slot",
    )

    published = Crig::Tool::PublishedContext.new
    dispatch = Dispatch.new(Id.from_raw(6), false).with_scope(published)
    answer = Replayer.for_key(log, Key.from("tool:add")).serve(record.kind, dispatch).into_outcome
    answer.should be_a(Outcome)
    published.result_context.not_nil!.slots["total"].as_i.should eq(3)
  end

  it "reports how many records it has left" do
    replayer = Replayer.for_key(two_records, Key.from("model"))
    replayer.remaining.should eq(2)
  end
end
