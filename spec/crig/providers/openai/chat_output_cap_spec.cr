require "../../../spec_helper"

# GPT-5+ and the numeric o-series reject the legacy `max_tokens`, so the
# OpenAI Chat wire renames it to `max_completion_tokens`
# (`providers/openai/completion/tests.rs`).
private def chat_body(model : String, max_tokens : Int64?, additional : String? = nil) : JSON::Any
  request = Crig::Completion::Request::CompletionRequest.new(
    [Crig::Completion::Message.user("hi")],
    max_tokens: max_tokens,
    additional_params: additional.try { |json| JSON.parse(json) },
  )
  params = Crig::Providers::OpenAI::Chat::OpenAIRequestParams.new(model, request)
  Crig::Providers::OpenAI::Chat::CompletionRequest.from_openai_request_params(params).to_json_value
end

describe "OpenAI Chat output cap spelling" do
  it "reads exactly the reasoning families" do
    [
      "gpt-5", "gpt-5.1", "gpt-5.2", "gpt-5-nano", "gpt-5-2025-08-07", "gpt-6",
      "o1", "o1-mini", "o3", "o3-mini", "o4-mini", "o4-mini-2025-04-16",
    ].each do |model|
      Crig::Providers::OpenAI.openai_reasoning_model?(model).should be_true
    end

    [
      "gpt-4o", "gpt-4o-mini", "gpt-4.1", "gpt-4.1-nano", "gpt-4-turbo",
      "gpt-3.5-turbo", "chatgpt-4o-latest", "Qwen/Qwen3-4B",
      "openai/gpt-oss-20b", "gpt-oss-120b", "llama-3.1-8b-instruct",
      "gpt-45", "gpt-", "o", "opus", "o5x", "",
    ].each do |model|
      Crig::Providers::OpenAI.openai_reasoning_model?(model).should be_false
    end
  end

  it "renames the cap for a reasoning model" do
    body = chat_body("gpt-5", 4096_i64)
    body["max_completion_tokens"].as_i64.should eq(4096)
    body.as_h.has_key?("max_tokens").should be_false
  end

  it "keeps the legacy cap for a non-reasoning model" do
    body = chat_body("gpt-4o-mini", 4096_i64)
    body["max_tokens"].as_i64.should eq(4096)
    body.as_h.has_key?("max_completion_tokens").should be_false
  end

  it "carries neither spelling without a cap" do
    body = chat_body("gpt-5", nil)
    body.as_h.has_key?("max_tokens").should be_false
    body.as_h.has_key?("max_completion_tokens").should be_false
  end

  it "keeps a caller-supplied modern cap and upgrades a caller-supplied legacy one" do
    modern = chat_body("gpt-5", 4096_i64, %({"max_completion_tokens":48}))
    modern["max_completion_tokens"].as_i64.should eq(48)
    modern.as_h.has_key?("max_tokens").should be_false

    legacy = chat_body("gpt-5", nil, %({"max_tokens":48}))
    legacy["max_completion_tokens"].as_i64.should eq(48)
    legacy.as_h.has_key?("max_tokens").should be_false
  end
end
