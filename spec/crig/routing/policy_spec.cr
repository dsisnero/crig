require "../../spec_helper"

# The routing policy: labeled models, keyworded routes, and the deterministic
# selection order (priority, then specificity, then declaration).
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

describe Crig::Routing::Policy do
  it "lists the default first and each target once" do
    routing_policy.targets.map(&.label).should eq(["default", "fast", "review", "plan"])
  end

  it "selects by priority, then specificity, then declaration order" do
    policy = Routing::Policy.new(
      routing_handle("default", "default"),
      [
        Routing::Route.new("specific", routing_handle("specific", "specific"), ["plan"], priority: 100),
        Routing::Route.new("urgent", routing_handle("urgent", "urgent"), ["plan"], priority: 10),
        Routing::Route.new("first", routing_handle("first", "first"), ["plan"], priority: 10),
      ],
    )

    route, confidence = policy.route_for("make a plan")

    route.should_not be_nil
    route.as(Routing::Route).name.should eq("urgent")
    confidence.should eq(1.0)
  end

  it "reports the share of the winning rule's keywords the prompt carried" do
    route, confidence = routing_policy.route_for("please review that")

    route.as(Routing::Route).name.should eq("review")
    confidence.should be_close(1.0 / 3.0, 1e-9)
  end

  it "matches nothing when the prompt carries no keyword" do
    route, confidence = routing_policy.route_for("summarize the meeting")

    route.should be_nil
    confidence.should eq(0.0)
  end

  it "refuses a policy with no routes, a negative distance, or an unlabeled model" do
    expect_raises(ArgumentError) do
      Routing::Policy.new(routing_handle("default", "default"))
    end

    expect_raises(ArgumentError) do
      Routing::Policy.new(routing_handle("default", "default"), [Routing::Route.new("r", routing_handle("r", "r"), ["x"])], -1)
    end

    expect_raises(ArgumentError) do
      Routing::Policy.new(
        routing_handle("default", "default"),
        [Routing::Route.new("unlabeled", Crig::ModelHandle.new(FakeCompletionClientModel.new("u")), ["x"])],
      )
    end
  end
end
