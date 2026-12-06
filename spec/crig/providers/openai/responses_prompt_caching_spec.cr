require "../../../spec_helper"

# The OpenAI Responses request carries the prompt-cache affinity key and
# retention policy through `additional_params`, and the reply states the
# retention it used; both routes preserve configured values and omit unset ones
# (upstream `openai/wire/route/tests.rs`,
# `encoded_cache_affinity_and_retention_preserve_configured_values`).
private def responses_cache_body(additional : JSON::Any?) : JSON::Any
  model = Crig::Providers::OpenAI::ResponsesCompletionModel.new(
    Crig::Providers::OpenAI::Client.new("test-key"), "gpt")
  builder = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("Hi")
  builder = builder.additional_params(additional) if additional
  model.create_completion_request(builder.build)
end

describe "OpenAI Responses prompt caching controls" do
  it "encodes the configured cache controls on the Responses request" do
    body = responses_cache_body(JSON.parse(%({"prompt_cache_key":"changed-task-key","prompt_cache_retention":"24h"})))

    body["prompt_cache_key"].as_s.should eq("changed-task-key")
    body["prompt_cache_retention"].as_s.should eq("24h")
  end

  it "omits unset cache controls" do
    body = responses_cache_body(nil)

    body.as_h.has_key?("prompt_cache_key").should be_false
    body.as_h.has_key?("prompt_cache_retention").should be_false
  end

  it "reads the retention a reply states" do
    reply = JSON.parse(%({"id":"resp","object":"response","status":"completed","model":"gpt","output":[],"prompt_cache_retention":"24h"}))

    Crig::Providers::OpenAI::Envelope.from_reply(reply).prompt_cache_retention.should eq("24h")
  end
end
