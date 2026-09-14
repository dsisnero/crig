require "../../spec_helper"

class CompletionResponseMetadataHook
  include Crig::AgentHook

  getter metadata = [] of Crig::Completion::ResponseMetadata

  def on_event(ctx : Crig::HookContext, event : Crig::StepEvent) : Crig::Flow
    Crig::Flow.cont
  end

  def on_completion_response(ctx : Crig::HookContext, event : Crig::StepEvent) : Crig::ObservationAction
    @metadata << event.response_metadata.not_nil!
    Crig::ObservationAction.cont
  end
end

module Crig
  describe "completion-response hook conformance" do
    it "receives normalized raw metadata through its dedicated observer" do
      model = FakeCompletionClientModel.new("hooked")
      hook = CompletionResponseMetadataHook.new

      AgentRunner(typeof(model)).new(model)
        .max_turns(1)
        .add_hook(hook)
        .run(Completion::Message.user("hello"))

      hook.metadata.size.should eq(1)
      hook.metadata.first.raw.as_s.should eq("raw:hooked")
      hook.metadata.first.usage.output_tokens.should eq(1)
    end
  end
end
