require "../../../spec_helper"

# Explicit native public model: actual unary/NDJSON HTTP goes through one
# indexed driver; the default public completion separately adopts /v1.
private alias OllamaWireModel = Crig::Providers::Ollama::ChatModel(Crig::Providers::Ollama::Wire::Chat)

private def ollama_wire_model(server : LocalSpecServer) : OllamaWireModel
  Crig::Providers::Ollama::Client.from_config(Crig::Providers::Ollama::OllamaConfig.new(server.base_url)).native_completion_model("qwen3")
end

private def ollama_wire_prompt : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hi").build
end

describe "Ollama's model on its wire" do
  it "decodes a unary turn, minting a call id the daemon did not send" do
    server = LocalSpecServer.start do |context|
      context.response.content_type = "application/json"
      context.response.print(
        %({"model":"qwen3","created_at":"2026-01-01T00:00:00Z",) +
        %("message":{"role":"assistant","content":"","tool_calls":[{"type":"function",) +
        %("function":{"name":"lookup_order","arguments":{"order_id":"A-1"}}}]},) +
        %("done":true,"done_reason":"stop","prompt_eval_count":9,"eval_count":2}),
      )
    end
    next unless server

    response = ollama_wire_model(server).completion(ollama_wire_prompt)
    server.close

    call = response.choice.find { |part| part.kind.tool_call? }.not_nil!.tool_call.not_nil!
    call.function.name.should eq("lookup_order")
    call.function.arguments["order_id"].as_s.should eq("A-1")
    # The daemon sent no id: rig mints one, and it is never the tool's name.
    call.id.wire.empty?.should be_false
    call.id.wire.should_not eq("lookup_order")
    response.usage.input_tokens.should eq(9)
    response.usage.output_tokens.should eq(2)
  end

  it "presents streamed indexed events and the original folded response" do
    server = LocalSpecServer.start do |context|
      context.response.content_type = "application/x-ndjson"
      context.response.print(
        %({"model":"qwen3","created_at":"2026-01-01T00:00:00Z",) +
        %("message":{"role":"assistant","content":"say "},"done":false}\n) +
        %({"model":"qwen3","created_at":"2026-01-01T00:00:00Z",) +
        %("message":{"role":"assistant","content":"hi"},"done":true,) +
        %("done_reason":"stop","prompt_eval_count":4,"eval_count":2}\n),
      )
    end
    next unless server

    response = ollama_wire_model(server).stream(ollama_wire_prompt)
    items = [] of Crig::Streaming::Item(Crig::Streaming::StreamEvent)
    response.each_item { |item| items << item }
    server.close

    items.compact_map(&.event).select(&.event.text?).map(&.text).should eq(["say ", "hi"])
    final = response.finish
    # The terminal record as the daemon wrote it, and the usage it reported.
    final.raw["done_reason"].as_s.should eq("stop")
    final.raw["model"].as_s.should eq("qwen3")
    final.usage.input_tokens.should eq(4)
    final.usage.output_tokens.should eq(2)
  end

  it "surfaces a refused streamed request's status, body and headers" do
    server = LocalSpecServer.start do |context|
      context.response.status_code = 429
      context.response.headers["retry-after"] = "7"
      context.response.content_type = "application/json"
      context.response.print(%({"error":"rate limited"}))
    end
    next unless server

    error = expect_raises(Crig::ProviderError) do
      ollama_wire_model(server).stream(ollama_wire_prompt).finish
    end
    server.close

    error.provider_response_status.should eq(429)
    error.provider_response_body.should eq(%({"error":"rate limited"}))
    error.provider_response_headers.not_nil!["retry-after"].should eq("7")
    error.retryable?.should be_true
  end
end
