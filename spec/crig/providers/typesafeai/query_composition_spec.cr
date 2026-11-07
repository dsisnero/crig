require "../../../spec_helper"

# Query composition (upstream `rig-typesafeai/src/questions.rs`'s
# `NamedQuery`/`JoinedQuery`/`MappedQuery` and `validation.rs`, #2550):
# standalone ids, flattened joins, runtime maps and projections.
private alias JevNoul = Crig::Providers::Typesafeai::Noul
private alias JevNoulAnswer = Crig::Providers::Typesafeai::NoulAnswer
private alias JevQuery = Crig::Providers::Typesafeai::Query
private alias JevQuestionMap = Crig::Providers::Typesafeai::QuestionMap
private alias JevValidation = Crig::Providers::Typesafeai::Validation

# A caller's own object-shaped query: the field name is the wire id, as serde
# would name it.
private struct JevRenamed(Q)
  include JevQuery

  getter ready : Q

  def initialize(@ready : Q)
  end

  def questions_json : String
    JSON.build do |json|
      json.object do
        json.field("is_ready") { json.raw(@ready.questions_json) }
      end
    end
  end

  def decode(answers : JSON::Any)
    raw = answers["is_ready"]? || raise Crig::ProviderError.response("missing answer: is_ready")
    ready = @ready.decode(raw)
    JevRenamed(typeof(ready)).new(ready)
  end
end

describe "Typesafe's query composition (upstream #2550)" do
  # upstream `serde_names_and_joined_runtime_questions_decode_independently`
  it "serializes names and decodes joined runtime questions independently" do
    named = JevRenamed(JevNoul).new(JevNoul.new("Ready?"))
    dynamic = JevQuestionMap(JevNoul).new({"review" => JevNoul.new("Review?")})
    query = named.join(dynamic)

    JevValidation.request_ids(query.questions_json).should eq(Set{"is_ready", "review"})

    named_answer, dynamic_answer = query.decode(JSON.parse(%({
      "is_ready":{"type":"noul","noul":0.9},
      "review":{"type":"noul","noul":0.2}
    })))

    named_answer.ready.noul.should eq(0.9)
    dynamic_answer["review"].noul.should eq(0.2)
  end

  # upstream `rejects_duplicate_ids_and_choices`, id half
  it "refuses the same id twice in one joined request" do
    question = JevNoul.new("Which team?")
    query = question.named("route").join(question.named("route"))

    expect_raises(Crig::ProviderError) do
      JevValidation.request_ids(query.questions_json)
    end
  end

  # upstream `serde_boundary_rejects_duplicate_keys_and_invalid_request_shapes`
  it "refuses duplicate keys and invalid request shapes" do
    [
      %({}),
      %([]),
      %({"":{"type":"noul","instructions":"Ready?"}}),
      %({"nested":{"ready":{"type":"noul","instructions":"Ready?"}}}),
    ].each do |raw|
      expect_raises(Crig::ProviderError) do
        JevValidation.request_ids(raw)
      end
    end

    expect_raises(Crig::ProviderError) do
      JevValidation.response_ids(
        %({"ready":{"type":"noul","noul":0.1},"ready":{"type":"noul","noul":0.9}})
      )
    end
  end

  it "refuses an empty runtime id" do
    expect_raises(Crig::ProviderError) do
      JevNoul.new("Ready?").named("")
    end
  end

  it "projects validated answers into an application value" do
    mapped = JevNoul.new("Ready?")
      .named("ready")
      .map(->(answer : JevNoulAnswer) { answer.noul * 100 })

    mapped.questions_json.should eq(
      %({"ready":{"type":"noul","instructions":"Ready?"}})
    )
    mapped.decode(JSON.parse(%({"ready":{"type":"noul","noul":0.9}}))).should eq(90.0)
  end

  it "refuses a reply keyed by another id" do
    query = JevNoul.new("Ready?").named("ready")

    expect_raises(Crig::ProviderError) do
      query.decode(JSON.parse(%({"other":{"type":"noul","noul":0.9}})))
    end

    expect_raises(Crig::ProviderError) do
      query.decode(JSON.parse(%({
        "ready":{"type":"noul","noul":0.9},
        "other":{"type":"noul","noul":0.9}
      })))
    end
  end

  it "refuses a runtime map whose answer ids differ from its questions" do
    query = JevQuestionMap(JevNoul).new({"review" => JevNoul.new("Review?")})

    expect_raises(Crig::ProviderError) do
      query.decode(JSON.parse(%({"review":{"type":"noul","noul":0.2},"extra":{"type":"noul","noul":0.1}})))
    end
  end
end
