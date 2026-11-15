require "../../../spec_helper"

# Ollama's `think` level, in `additional_params` (upstream
# `providers/ollama/tests.rs`'s `test_completion_request_with_level_*_think_param`):
# a string level reaches the daemon as the top-level `think` the API takes, beside
# `keep_alive`; model parameters stay in `options`; and a level the API does not
# define is refused before anything is sent.
private def think_param_request(think : String) : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequestBuilder.from_prompt("What is 2 + 2?")
    .preamble("You are a helpful assistant.")
    .temperature(0.7)
    .max_tokens(1_024_i64)
    .additional_params(
      JSON.parse(
        %({"think":#{think.to_json},"keep_alive":"-1m","num_ctx":4096}),
      ),
    )
    .build
end

private def think_param_body(think : String) : JSON::Any
  JSON.parse(
    Crig::Providers::Ollama::OllamaCompletionRequest
      .from_request("qwen3:8b", think_param_request(think))
      .to_json,
  )
end

describe "Ollama's think level" do
  it "sends a low level at the top level, beside keep_alive" do
    body = think_param_body("low")

    body.should eq(
      JSON.parse(%({
        "model":"qwen3:8b",
        "messages":[
          {"role":"system","content":"You are a helpful assistant."},
          {"role":"user","content":"What is 2 + 2?"}
        ],
        "stream":false,
        "think":"low",
        "keep_alive":"-1m",
        "options":{"temperature":0.7,"num_predict":1024,"num_ctx":4096}
      })),
    )
  end

  it "sends every level the API defines" do
    {"medium", "high"}.each do |level|
      body = think_param_body(level)
      body["think"].as_s.should eq(level)
      # The level is the `think` field, never an option.
      body["options"].as_h.has_key?("think").should be_false
    end
  end

  it "refuses a level the API does not define, before anything is sent" do
    error = expect_raises(Crig::EncodeError) do
      Crig::Providers::Ollama::OllamaCompletionRequest.from_request(
        "qwen3:8b",
        think_param_request("invalid"),
      )
    end

    error.message.to_s.should contain("`think` must be")
    error.provider_error.kind.request?.should be_true
  end
end
