require "../../spec_helper"

# CompletionResponse's origin accessors (upstream `impl CompletionResponse` in
# `completion/request.rs`): the provider name, the model the provider reported
# and its response id, read without reaching through the origin.
describe Crig::Completion::CompletionResponse do
  it "names its provider, the reported model and the response id" do
    origin = Crig::Completion::Origin.new("openai.responses", "openai", "requested-model")
    origin.response_model = "served-model"
    origin.response_id = "resp_1"
    response = Crig::Completion::CompletionResponse(JSON::Any).new(
      [Crig::Completion::AssistantContent.text("hi")],
      Crig::Completion::Usage.new,
      JSON.parse(%({})),
      origin: origin,
    )

    response.provider.should eq("openai")
    response.model.should eq("served-model")
    response.response_id.should eq("resp_1")
  end

  it "reports no model or id when the provider reported neither" do
    response = Crig::Completion::CompletionResponse(JSON::Any).new(
      [Crig::Completion::AssistantContent.text("hi")],
      Crig::Completion::Usage.new,
      JSON.parse(%({})),
      provider: "mock",
    )

    response.provider.should eq("mock")
    response.model.should be_nil
    response.response_id.should be_nil
  end
end
