require "../../spec_helper"

# Both agent modes: an agent with the routing hook selects deterministically,
# and one without it keeps the normal model selection.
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

describe Crig::Routing::Hook do
  it "routes an agent run through the model the policy names" do
    policy = routing_policy
    hook = Routing::Hook.new(Routing::Router.new(policy))

    response = Crig::AgentRunner(Crig::ModelHandle).new(policy.default_model)
      .add_hook(hook)
      .run(Crig::Completion::Message.user("please review this diff"))

    response.output.should eq("completion:review")
    hook.decisions.size.should eq(1)
    hook.decisions.first.rule.should eq("review")
  end

  it "keeps the normal selection for a prompt no route matches" do
    policy = routing_policy
    hook = Routing::Hook.new(Routing::Router.new(policy))

    response = Crig::AgentRunner(Crig::ModelHandle).new(policy.default_model)
      .add_hook(hook)
      .run(Crig::Completion::Message.user("summarize the meeting"))

    response.output.should eq("completion:default")
    hook.decisions.first.routed?.should be_false
  end

  it "leaves an agent without the hook on its normal selection" do
    policy = routing_policy

    response = Crig::AgentRunner(Crig::ModelHandle).new(policy.default_model)
      .run(Crig::Completion::Message.user("please review this diff"))

    response.output.should eq("completion:default")
  end

  it "installs through the agent's own builder" do
    policy = routing_policy
    hook = Routing::Hook.new(Routing::Router.new(policy))
    agent = Crig::AgentBuilder(Crig::ModelHandle).new(policy.default_model).build
      .model_routing(policy, hook)

    agent.prompt("plan the migration").send.should eq("completion:plan")
    hook.decisions.map(&.rule).should eq(["plan"])
  end

  it "records a decision for every turn it runs" do
    policy = routing_policy
    hook = Routing::Hook.new(Routing::Router.new(policy))

    Crig::AgentRunner(Crig::ModelHandle).new(policy.default_model)
      .add_hook(hook)
      .max_turns(2)
      .run(Crig::Completion::Message.user("review this"))

    hook.decisions.size.should be >= 1
  end
end
