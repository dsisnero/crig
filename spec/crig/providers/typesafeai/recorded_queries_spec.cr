require "../../../spec_helper"

# The recorded decision matrix whose hundredths-rounding sums to 0.99
# (upstream `recorded_rounded_probability_matrix`, #2550): the reply's
# probabilities are preserved as sent, not rescaled, and the runtime
# definitions survive the wire.
private alias JevAnswer = Crig::Providers::Typesafeai::Answer
private alias JevDynamicQuery = Crig::Providers::Typesafeai::DynamicQuery
private alias JevDynamicScoreAnswer = Crig::Providers::Typesafeai::DynamicScoreAnswer
private alias JevEvaluate = Crig::Providers::Typesafeai::Evaluate
private alias JevJevConfig = Crig::Providers::Typesafeai::JevConfig
private alias JevQuestion = Crig::Providers::Typesafeai::Question
private alias JevValidation = Crig::Providers::Typesafeai::Validation

private def jev_rounded_query : JevDynamicQuery
  fixture = Crig::TypesafeaiFixtures.parse("rounded.json")
  definitions = {} of String => JevQuestion
  fixture["request"]["questions"].as_h.each do |id, definition|
    definitions[id] = JevQuestion.from_json_value(definition)
  end
  JevDynamicQuery.new(definitions)
end

private def jev_rounded_model(reply : JSON::Any)
  transport = WireSpecStreamTransport.new(
    [Crig::HttpClient::WireFrame.text(reply.to_json)],
    "typesafe-rounded-1",
  )
  Crig::Driver::Model.new(JevJevConfig.new("jev-test-token"), transport)
end

describe "Typesafe's recorded rounded matrix (upstream #2550)" do
  it "replays the captured decision matrix without rescaling it" do
    fixture = Crig::TypesafeaiFixtures.parse("rounded.json")
    query = jev_rounded_query

    JevValidation.request_ids(query.questions_json).should eq(
      fixture["request"]["questions"].as_h.keys.to_set
    )

    result = JevEvaluate.call(
      jev_rounded_model(fixture["response"]),
      fixture["request"]["state"],
      query,
    )

    progress = JevDynamicScoreAnswer.decode(result.answers["a0_progress"])
    progress.probabilities.should eq({0 => 0.01, 1 => 0.23, 2 => 0.67, 3 => 0.08})
    (progress.probabilities.values.sum - 0.99).abs.should be < 1e-12

    # The answers serialize back to exactly what was recorded.
    JSON.parse(result.answers.to_json).should eq(fixture["response"]["answers"])
    result.provider_request_id.should eq("typesafe-rounded-1")
  end

  it "keeps a rounded answer readable without the transport" do
    fixture = Crig::TypesafeaiFixtures.parse("rounded.json")
    answers = jev_rounded_query.decode(fixture["response"]["answers"])

    answer = answers["a0_progress"]
    answer.should be_a(JevAnswer)
    answer.probabilities["3"].should eq(0.08)
  end
end
