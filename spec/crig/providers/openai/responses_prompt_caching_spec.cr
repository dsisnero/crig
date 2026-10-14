require "../../../spec_helper"

# The OpenAI Responses `AdditionalParameters` carries the prompt-cache affinity
# key and retention policy; both routes preserve configured values and omit
# unset ones (upstream `openai/wire/route/tests.rs`,
# `encoded_cache_affinity_and_retention_preserve_configured_values`).
describe "OpenAI Responses prompt caching controls" do
  it "preserves prompt cache affinity and retention through additional parameters" do
    params = Crig::Providers::OpenAI::AdditionalParameters.from_json_value(
      JSON.parse(%({"prompt_cache_key":"first-task-key","prompt_cache_retention":"24h"}))
    )

    params.prompt_cache_key.should eq("first-task-key")
    params.prompt_cache_retention.should eq("24h")

    value = params.to_json_value
    value["prompt_cache_key"].as_s.should eq("first-task-key")
    value["prompt_cache_retention"].as_s.should eq("24h")
  end

  it "encodes the configured cache controls on the Responses request" do
    model = Crig::Providers::OpenAI::ResponsesCompletionModel.new(
      Crig::Providers::OpenAI::Client.new("test-key"), "gpt")
    request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("Hi")
      .additional_params(JSON.parse(%({"prompt_cache_key":"changed-task-key","prompt_cache_retention":"24h"})))
      .build

    payload = model.create_completion_request(request).to_json_value
    payload["prompt_cache_key"].as_s.should eq("changed-task-key")
    payload["prompt_cache_retention"].as_s.should eq("24h")
  end

  it "omits unset cache controls" do
    value = Crig::Providers::OpenAI::AdditionalParameters.new.to_json_value
    value.as_h.has_key?("prompt_cache_key").should be_false
    value.as_h.has_key?("prompt_cache_retention").should be_false
  end
end
