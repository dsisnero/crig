class NativeRetryHook
  include Crig::AgentHook

  def on_event(ctx : Crig::HookContext, event : Crig::StepEvent) : Crig::Flow
    Crig::Flow.cont
  end

  def on_invalid_tool_call(ctx : Crig::HookContext, event : Crig::StepEvent) : Crig::InvalidToolCallAction
    Crig::InvalidToolCallAction.retry("call lookup instead")
  end
end
