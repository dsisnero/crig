require "./spec_helper"

describe "prompt request async APIs" do
  it "supports async agent prompt sends" do
    model = FakeCompletionModel.new
    agent = Crig::Agent(FakeCompletionModel).new(model)

    result = agent.prompt("hello").send_async.receive

    result.unwrap.should eq("ok")
    request = model.last_request
    request.should_not be_nil
    request.try(&.chat_history.last.role.to_s).should eq("User")
  end
end
