require "../../../support/ollama_native"

# Pinned native chat/tests.rs sends raw think values exactly as written,
# beside keep_alive; typed generation efforts have their own mapped refusals.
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
  OllamaNative.sent(think_param_request(think), OllamaNative.wire("qwen3:8b"))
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

  it "sends an arbitrary raw level without interpreting it" do
    think_param_body("invalid")["think"].as_s.should eq("invalid")
    think_param_body("HIGH")["think"].as_s.should eq("HIGH")
  end
end
