require "../../spec_helper"

class RouteToModelHook
  include Crig::AgentHook

  getter observed = [] of {String?, String?, String?}

  def initialize(@replacement : Crig::ModelHandle)
  end

  def on_event(ctx : Crig::HookContext, event : Crig::StepEvent) : Crig::Flow
    Crig::Flow.cont
  end

  def on_model_select(ctx : Crig::HookContext, event : Crig::ModelSelection) : Crig::ModelSelectionAction
    @observed << {event.previous_model.try(&.label), event.default_model.label, event.selected_model.label}
    Crig::ModelSelectionAction.select(@replacement)
  end
end

class StopModelSelectionHook
  include Crig::AgentHook

  def on_event(ctx : Crig::HookContext, event : Crig::StepEvent) : Crig::Flow
    Crig::Flow.cont
  end

  def on_model_select(ctx : Crig::HookContext, event : Crig::ModelSelection) : Crig::ModelSelectionAction
    Crig::ModelSelectionAction.stop("routing denied")
  end
end

class TypedOnlySelectionModel
  include Crig::Completion::CompletionModel

  def completion(request : Crig::Completion::Request::CompletionRequest)
    Crig::Completion::CompletionResponse(String).new(
      Crig::OneOrMany(Crig::Completion::AssistantContent).one(
        Crig::Completion::AssistantContent.text("completion:typed")
      ),
      Crig::Completion::Usage.new(output_tokens: 1),
      "raw:typed",
    )
  end

  def stream(request : Crig::Completion::Request::CompletionRequest)
    Crig::StreamingCompletionResponse(Crig::FinalCompletionResponse).stream(
      ["chunk:typed"],
      Crig::FinalCompletionResponse.new,
    )
  end

  def completion_request(prompt : Crig::Completion::Message | String) : Crig::Completion::Request::CompletionRequestBuilder
    Crig::Completion::Request::CompletionRequestBuilder.from_prompt(prompt)
  end
end

module Crig
  describe "runtime model selection" do
    it "erases a typed completion model without requiring the dynamic interface" do
      handle = ModelHandle.new(TypedOnlySelectionModel.new)

      AgentRunner(ModelHandle).new(handle)
        .run(Completion::Message.user("hello"))
        .output.should eq("completion:typed")
    end

    it "routes a runner attempt through the model selected by its hook" do
      default_model = ModelHandle.named("default", FakeCompletionClientModel.new("default"))
      routed_model = ModelHandle.named("routed", FakeCompletionClientModel.new("routed"))
      hook = RouteToModelHook.new(routed_model)

      response = AgentRunner(ModelHandle).new(default_model)
        .add_hook(hook)
        .run(Completion::Message.user("hello"))

      response.output.should eq("completion:routed")
      hook.observed.should eq([{nil, "default", "default"}])
    end

    it "keeps an existing runner on its model snapshot when the agent changes defaults" do
      default_model = ModelHandle.named("default", FakeCompletionClientModel.new("default"))
      replacement = ModelHandle.named("replacement", FakeCompletionClientModel.new("replacement"))
      agent = AgentBuilder(ModelHandle).new(default_model).build
      snapshot = agent.runner(Completion::Message.user("before replacement"))

      agent.set_model(replacement)

      snapshot.run(Completion::Message.user("snapshot")).output.should eq("completion:default")
      agent.runner(Completion::Message.user("after replacement"))
        .run(Completion::Message.user("after replacement"))
        .output.should eq("completion:replacement")
    end

    it "uses a per-request model override without changing the agent default" do
      default_model = ModelHandle.named("default", FakeCompletionClientModel.new("default"))
      override = ModelHandle.named("override", FakeCompletionClientModel.new("override"))
      agent = AgentBuilder(ModelHandle).new(default_model).build

      agent.prompt("override this run").using_model(override).send.should eq("completion:override")
      agent.prompt("keep the default").send.should eq("completion:default")
    end

    it "stops before request preparation or provider execution when selection is denied" do
      model = FakeCompletionClientModel.new("default")
      handle = ModelHandle.named("default", model)

      error = expect_raises(Completion::PromptError) do
        AgentRunner(ModelHandle).new(handle)
          .add_hook(StopModelSelectionHook.new)
          .run(Completion::Message.user("do not call the provider"))
      end

      error.message.not_nil!.should contain("routing denied")
      model.last_request.should be_nil
    end

    it "routes the runner streaming surface through the selected model" do
      default_model = ModelHandle.named("default", FakeCompletionClientModel.new("default"))
      routed_model = ModelHandle.named("routed", FakeCompletionClientModel.new("routed"))
      hook = RouteToModelHook.new(routed_model)
      stream = AgentRunner(ModelHandle).new(default_model)
        .add_hook(hook)
        .stream(Completion::Message.user("hello"))
      deltas = [] of String

      while item = stream.receive?
        case item
        when StreamTextDelta then deltas << item.delta
        when StreamError     then raise item.error
        else
        end
      end

      # The streamed surface drives the selected model's own stream (upstream
      # `StreamingTurnSource`), so the delta is the routed model's chunk, not a
      # replay of its unary completion.
      deltas.should eq(["chunk:routed"])
      hook.observed.should eq([{nil, "default", "default"}])
    end

    it "resets the previous model when a runner starts another independent run" do
      default_model = ModelHandle.named("default", FakeCompletionClientModel.new("default"))
      routed_model = ModelHandle.named("routed", FakeCompletionClientModel.new("routed"))
      hook = RouteToModelHook.new(routed_model)
      runner = AgentRunner(ModelHandle).new(default_model).add_hook(hook)

      runner.run(Completion::Message.user("first"))
      runner.run(Completion::Message.user("second"))

      hook.observed.should eq([
        {nil, "default", "default"},
        {nil, "default", "default"},
      ])
    end
  end
end
