require "../../../../spec_helper"

# Upstream providers/ollama/chat/tests.rs: the shared merge owns raw placement,
# tools append, and the base validates the values the upper layers actually send.
private def ollama_placed_body(request, mode = Crig::Wire::Mode::Unary)
  wire = Crig::Providers::Ollama::OllamaConfig.new.native_completion("qwen3:8b")
  encoded = wire.encode(request, mode)
  JSON.parse(String.new(encoded.body.bytes.not_nil!))
end

private def ollama_placed_tool
  Crig::Completion::ToolDefinition.new("typed", "a tool", JSON.parse(%({"type":"object"})))
end

describe "Ollama's native raw parameter placement" do
  it "keeps the seven endpoint keys at the top, merges options and appends tools" do
    raw = JSON.parse(<<-JSON)
        {"think":"HIGH","keep_alive":300,
         "options":{"temperature":0.2,"top_k":40},"seed":7,
         "logprobs":true,"top_logprobs":2,"truncate":false,"shift":false,
         "format":"json",
         "tools":[{"type":"function","function":{"name":"raw","parameters":{}}}]}
      JSON
    request = Crig::Completion::Request::CompletionRequest.new(
      [Crig::Completion::Message.user("What is 2 + 2?")],
      temperature: 0.9,
      tools: [ollama_placed_tool],
      additional_params: raw,
    )
    body = ollama_placed_body(request, Crig::Wire::Mode::Streaming)
    body.should eq(JSON.parse(<<-JSON))
      {"model":"qwen3:8b","messages":[{"role":"user","content":"What is 2 + 2?"}],
       "tools":[
         {"type":"function","function":{"name":"typed","description":"a tool","parameters":{"type":"object"}}},
         {"type":"function","function":{"name":"raw","parameters":{}}}],
       "options":{"temperature":0.2,"top_k":40,"seed":7},"stream":true,
       "think":"HIGH","keep_alive":300,"logprobs":true,"top_logprobs":2,
       "truncate":false,"shift":false,"format":"json"}
      JSON
  end

  it "leaves out an empty options object" do
    request = Crig::Completion::Request::CompletionRequest.new([Crig::Completion::Message.user("hi")])
    ollama_placed_body(request).as_h.has_key?("options").should be_false
  end

  it "preserves raw tools when a request is encoded again" do
    raw = %({"tools":[{"type":"function","function":{"name":"raw","parameters":{}}}],"num_ctx":2048})
    request = Crig::Completion::Request::CompletionRequest.new(
      [Crig::Completion::Message.user("hi")], additional_params: JSON.parse(raw)).provider_option(Crig::Providers::Ollama::OllamaOptions.new.num_ctx(4096_i64))
    stored = request.to_json
    first = ollama_placed_body(request)
    request.additional_params.should eq(JSON.parse(raw))
    request.to_json.should eq(stored)
    ollama_placed_body(request).should eq(first)
  end

  it "refuses malformed final options, keep_alive and raw tools" do
    [
      { %({"options":true}), "options" },
      { %({"keep_alive":true}), "keep_alive" },
      { %({"tools":{}}), "additional_params.tools" },
      { %(["not","an","object"]), "additional_params" },
    ].each do |(raw, field)|
      request = Crig::Completion::Request::CompletionRequest.new(
        [Crig::Completion::Message.user("hi")], additional_params: JSON.parse(raw))
      error = expect_raises(Crig::EncodeError) { ollama_placed_body(request) }
      error.message.to_s.should contain(field)
    end
    request = Crig::Completion::Request::CompletionRequest.new(
      [Crig::Completion::Message.user("hi")], tools: [ollama_placed_tool],
      tool_choice: Crig::Completion::ToolChoice.required,
    )
    ollama_placed_body(request).as_h.has_key?("tool_choice").should be_false
  end

  it "defers an output schema while tools can still be called" do
    schema = JSON.parse(%({"type":"object"}))
    plain = Crig::Completion::Request::CompletionRequest.new(
      [Crig::Completion::Message.user("hi")], output_schema: schema)
    ollama_placed_body(plain)["format"].should eq(schema)
    request = Crig::Completion::Request::CompletionRequest.new(
      [Crig::Completion::Message.user("hi")], tools: [ollama_placed_tool], output_schema: schema)
    ollama_placed_body(request).as_h.has_key?("format").should be_false
    result = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::User,
      [Crig::Completion::UserContent.tool_result("typed", "ok").as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)],
    )
    answered = Crig::Completion::Request::CompletionRequest.new(
      [Crig::Completion::Message.user("hi"), result], tools: [ollama_placed_tool], output_schema: schema)
    ollama_placed_body(answered)["format"].should eq(schema)
  end
end
