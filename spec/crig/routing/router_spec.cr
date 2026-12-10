require "../../spec_helper"

# The chooser itself: a decision before any provider call, its receipt, and the
# typed decision question it answers as a `Crig::Decision::Source`.
private alias Routing = Crig::Routing

private def routing_handle(label : String, name : String) : Crig::ModelHandle
  Crig::ModelHandle.named(label, FakeCompletionClientModel.new(name))
end

private def routing_policy
  Routing::Policy.new(
    routing_handle("default", "default"),
    [
      Routing::Route.new("fast", routing_handle("fast", "fast"), ["hello", "hi", "thanks"]),
      Routing::Route.new("review", routing_handle("review", "review"), ["review", "audit", "diff"], intent: Routing::Intent::Review),
      Routing::Route.new("plan", routing_handle("plan", "plan"), ["plan", "roadmap"], priority: 10),
    ],
  )
end

describe Crig::Routing::Router do
  it "decides before any provider call" do
    decision = Routing::Router.new(routing_policy).decide("please audit this diff")

    decision.routed?.should be_true
    decision.rule.should eq("review")
    decision.intent.should eq(Routing::Intent::Review)
    decision.selected_label.should eq("review")
    decision.selected.label.should eq("review")
    decision.candidates.map(&.label).should eq(["default", "fast", "review", "plan"])
    decision.confidence.should be_close(2.0 / 3.0, 1e-9)
    decision.reason.should contain("route \"review\" matched 2 of 3 keywords")
  end

  it "keeps a model the caller names as the default for an unmatched prompt" do
    other = routing_handle("other", "other")

    decision = Routing::Router.new(routing_policy).decide("summarize the meeting", other)

    decision.routed?.should be_false
    decision.rule.should eq("default")
    decision.selected.label.should eq("other")
    decision.confidence.should eq(0.0)
    decision.reason.should eq("no route matched, so the default model answers")
  end

  it "reads a message prompt as its text" do
    Routing::Router.new(routing_policy)
      .decide(Crig::Completion::Message.user("review this"))
      .selected.label.should eq("review")
  end

  it "records a receipt a caller can log" do
    receipt = JSON.parse(Routing::Router.new(routing_policy).decide("plan the work").to_json)

    receipt["rule"].as_s.should eq("plan")
    receipt["intent"].raw.should be_nil
    receipt["selected"].as_s.should eq("plan")
    receipt["candidates"].as_a.map(&.as_s).should eq(["default", "fast", "review", "plan"])
    receipt["confidence"].as_f.should eq(0.5)
    receipt["routed"].as_bool.should be_true
    receipt["reason"].as_s.should contain("route \"plan\"")
  end

  it "answers a typed decision question over its candidates" do
    policy = routing_policy
    question = Crig::Decision::Choice(String).new(
      "Which model should answer?",
      policy.targets.compact_map { |model| model.label.try { |label| {label, "the #{label} model"} } },
    )

    result = Routing::Router.new(policy).evaluate("please audit this diff", question)

    result.answers.choice.should eq("review")
    result.answers.probabilities["review"].should eq(1.0)
    result.answers.probabilities["default"].should eq(0.0)
    result.model.should eq(Routing::Router::MODEL)
  end

  it "refuses a question whose alternatives are not its candidates" do
    question = Crig::Decision::Choice(String).new("Which?", [{"fast", "fast"}, {"plan", "plan"}])

    error = expect_raises(Crig::ProviderError) do
      Routing::Router.new(routing_policy).evaluate("please audit this diff", question)
    end

    error.message.to_s.should contain("choice labels differ from the requested alternatives")
  end
end
