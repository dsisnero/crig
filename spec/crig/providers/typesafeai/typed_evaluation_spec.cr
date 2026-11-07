require "../../../spec_helper"

# Typed evaluation over the recorded Jev fixtures (upstream
# `rig-typesafeai/src/{tests,query_tests}.rs`, #2550): the question set
# serializes to the recorded request, and the recorded reply decodes into the
# caller's answer types through the driver.
private alias JevChoice = Crig::Providers::Typesafeai::Choice
private alias JevChoiceAnswer = Crig::Providers::Typesafeai::ChoiceAnswer
private alias JevDynamicScore = Crig::Providers::Typesafeai::DynamicScore
private alias JevDynamicScoreAnswer = Crig::Providers::Typesafeai::DynamicScoreAnswer
private alias JevEvaluate = Crig::Providers::Typesafeai::Evaluate
private alias JevJevConfig = Crig::Providers::Typesafeai::JevConfig
private alias JevNoul = Crig::Providers::Typesafeai::Noul
private alias JevNoulAnswer = Crig::Providers::Typesafeai::NoulAnswer
private alias JevQuery = Crig::Providers::Typesafeai::Query
private alias JevScore = Crig::Providers::Typesafeai::Score
private alias JevScoreAnswer = Crig::Providers::Typesafeai::ScoreAnswer

private enum JevRoute
  Billing
  Technical
  Other
end

private enum JevUrgency
  NoDeadline
  WithinWeek
  Today
end

# A caller's object-shaped batch: the field names are the wire ids.
private struct JevBatch(R, U, F)
  include JevQuery

  getter route : R
  getter urgency : U
  getter refund : F

  def initialize(@route : R, @urgency : U, @refund : F)
  end

  def questions_json : String
    JSON.build do |json|
      json.object do
        json.field("route") { json.raw(@route.questions_json) }
        json.field("urgency") { json.raw(@urgency.questions_json) }
        json.field("refund_requested") { json.raw(@refund.questions_json) }
      end
    end
  end

  def decode(answers : JSON::Any)
    route = @route.decode(field(answers, "route"))
    urgency = @urgency.decode(field(answers, "urgency"))
    refund = @refund.decode(field(answers, "refund_requested"))
    JevBatch(typeof(route), typeof(urgency), typeof(refund)).new(route, urgency, refund)
  end

  def to_json(json : JSON::Builder) : Nil
    json.object do
      json.field "route", @route
      json.field "urgency", @urgency
      json.field "refund_requested", @refund
    end
  end

  private def field(answers : JSON::Any, id : String) : JSON::Any
    answers[id]? || raise Crig::ProviderError.response("missing answer: #{id}")
  end
end

# A structured description as the caller writes it.
private struct JevDescription
  include JSON::Serializable

  getter description : String
  getter examples : Array(String)

  def initialize(@description : String, @examples : Array(String))
  end
end

# A structured level as the caller writes it.
private struct JevDeadline
  include JSON::Serializable

  getter deadline : String

  def initialize(@deadline : String)
  end
end

private def jev_triage_batch
  JevBatch.new(
    JevChoice(JevRoute).new(
      "Which team should handle the customer message?",
      [
        {JevRoute::Billing, "Charges, payments, and refunds"},
        {JevRoute::Technical, "Software faults"},
        {JevRoute::Other, "Anything else"},
      ],
    ),
    JevScore(JevUrgency).new(
      "How soon does the customer ask for action?",
      [
        {JevUrgency::NoDeadline, "No deadline"},
        {JevUrgency::WithinWeek, "Within a week"},
        {JevUrgency::Today, "Today"},
      ],
    ),
    JevNoul.new("Does the customer explicitly request a refund?"),
  )
end

private def jev_model(reply : JSON::Any)
  transport = WireSpecStreamTransport.new(
    [Crig::HttpClient::WireFrame.text(reply.to_json)],
    "typesafe-request-1",
  )
  Crig::Driver::Model.new(JevJevConfig.new("jev-test-token"), transport)
end

describe "Typesafe's typed evaluation (upstream #2550)" do
  # upstream `named_query_replays_and_assessment_roundtrips`
  it "replays the recorded triage batch into named answers" do
    fixture = Crig::TypesafeaiFixtures.parse("triage.json")
    batch = jev_triage_batch

    JSON.parse(batch.questions_json).should eq(fixture["request"]["questions"])

    result = JevEvaluate.call(jev_model(fixture["response"]), fixture["request"]["state"], batch)

    result.answers.route.choice.should eq(JevRoute::Billing)
    result.answers.urgency.score.should eq(2.0)
    result.answers.urgency.probabilities[JevUrgency::Today].should eq(1.0)
    result.answers.refund.noul.should eq(0.99)
    result.model.should eq("jev-1.13.0")
    result.usage.try(&.input_tokens).should eq(403)
    result.usage.try(&.output_tokens).should eq(70)
    result.provider_request_id.should eq("typesafe-request-1")

    # Typed answers round-trip through their own stored form.
    saved = JSON.parse(result.answers.to_json)
    saved["refund_requested"]?.should_not be_nil
    JevChoiceAnswer(JevRoute).from_json(saved["route"].to_json).choice.should eq(JevRoute::Billing)
    JevNoulAnswer.from_json(saved["refund_requested"].to_json).noul.should eq(0.99)
  end

  # upstream `named_query_rejects_mismatched_answer_types`
  # upstream `rejects_missing_and_extra_response_ids`
  it "refuses a reply whose ids differ from the request" do
    [
      %({"model":"test","answers":{}}),
      %({"model":"test","answers":{"ready":{"type":"noul","noul":0.8},"extra":{"type":"noul","noul":0.5}}}),
    ].each do |reply|
      error = expect_raises(Crig::ProviderError) do
        JevEvaluate.call(
          jev_model(JSON.parse(reply)),
          "state",
          JevNoul.new("Ready?").named("ready"),
        )
      end
      error.message.to_s.should contain("response question IDs differ from request")
    end
  end

  # upstream `named_query_rejects_mismatched_answer_types`
  it "refuses typed fields that do not match the question kind" do
    fixture = Crig::TypesafeaiFixtures.parse("triage.json")
    answers = fixture["response"]["answers"].as_h
    answers["route"] = JSON.parse(%({"type":"noul","noul":0.8}))

    expect_raises(Crig::ProviderError) do
      jev_triage_batch.decode(JSON::Any.new(answers))
    end
  end

  # upstream `recorded_structured_batch_into_named_answers`
  it "replays the recorded structured batch, including an undescribed choice" do
    fixture = Crig::TypesafeaiFixtures.parse("structured.json")

    route = JevChoice(JevRoute).new(
      JSON.parse(%({"question":"Which team should handle this request?","focus":"Use the customer message"})),
      [
        {JevRoute::Billing, JevDescription.new("Charges and refunds", ["duplicate charge"])},
        {JevRoute::Technical, JevDescription.new("Software faults", ["page crashes"])},
        {JevRoute::Other, nil},
      ],
    )
    urgency = JevDynamicScore.new(
      "How soon does the customer ask for action?",
      [
        JevDeadline.new("none"),
        JevDeadline.new("within a week"),
        JevDeadline.new("today"),
      ],
    )
    refund = JevNoul.new(JSON.parse(%({"question":"Does the customer explicitly request a refund?"})))
      .criteria(
        JevDescription.new("Explicit refund request", ["please refund"]),
        JevDescription.new("No explicit refund request", ["explain this charge"]),
      )

    batch = JevBatch.new(route, urgency, refund)
    JSON.parse(batch.questions_json).should eq(fixture["request"]["questions"])

    result = JevEvaluate.call(jev_model(fixture["response"]), fixture["request"]["state"], batch)

    result.answers.route.choice.should eq(JevRoute::Billing)
    result.answers.urgency.score.should eq(2.0)
    result.answers.refund.noul.should eq(0.99)

    # The recorded answers decode independently of the transport.
    replayed = batch.decode(fixture["response"]["answers"])
    replayed.route.choice.should eq(JevRoute::Billing)
    replayed.urgency.legend[2].should eq(fixture["response"]["answers"]["urgency"]["legend"]["2"])
  end
end
