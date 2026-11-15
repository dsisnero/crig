require "../../../../spec_helper"

# Ollama's chat wire and its NDJSON decoder (upstream
# `providers/ollama/wire.rs::Chat` + `OllamaDecoder`, #2538): `POST /api/chat`,
# NDJSON when streamed, and the v0.43 stream vocabulary on the other side. Only
# a `done: true` record ends the reply; EOF alone is truncation.
private alias WireUnderTest = Crig::Providers::Ollama::Wire::Chat

private def ollama_chat_wire(model : String = "qwen3") : WireUnderTest
  WireUnderTest.new(Crig::Providers::Ollama::OllamaConfig.new, model)
end

private def ollama_chat_request : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(
    chat_history: [Crig::Completion::Message.user("say hi")],
  )
end

private def ollama_chat_body(
  wire : WireUnderTest = ollama_chat_wire,
  mode : Crig::Wire::Mode = Crig::Wire::Mode::Unary,
) : JSON::Any
  encoded = wire.encode(ollama_chat_request, mode)
  JSON.parse(String.new(encoded.body.bytes.not_nil!))
end

# One record of the daemon's NDJSON stream.
private def ollama_record(
  content : String = "",
  thinking : String? = nil,
  done : Bool = false,
  done_reason : String? = nil,
  tool_calls : String? = nil,
  model : String = "qwen3",
  prompt_eval_count : Int64? = nil,
  eval_count : Int64? = nil,
) : String
  message = String.build do |io|
    io << %({"role":"assistant","content":) << content.to_json
    io << %(,"thinking":) << thinking.to_json if thinking
    io << %(,"tool_calls":) << tool_calls if tool_calls
    io << '}'
  end
  String.build do |io|
    io << %({"model":) << model.to_json
    io << %(,"created_at":"2026-01-01T00:00:00Z","message":) << message
    io << %(,"done":) << done
    io << %(,"done_reason":) << done_reason.to_json if done_reason
    io << %(,"prompt_eval_count":) << prompt_eval_count if prompt_eval_count
    io << %(,"eval_count":) << eval_count if eval_count
    io << '}'
  end
end

# Fold the given records through the wire, as `Model#call` does.
private def ollama_chat_fold(records : Array(String))
  Crig::Driver::Model.new(
    ollama_chat_wire,
    WireSpecLocalTransport.new(records.map { |record| Crig::HttpClient::WireFrame.text(record) }),
  ).call(ollama_chat_request)
end

describe "Ollama's chat wire" do
  it "encodes a unary request to /api/chat" do
    encoded = ollama_chat_wire.encode(ollama_chat_request, Crig::Wire::Mode::Unary)

    encoded.request.method.should eq("POST")
    # The daemon's address and the path, as upstream builds them.
    encoded.request.resource.should eq("#{Crig::Providers::Ollama::OLLAMA_API_BASE_URL}/api/chat")
    URI.parse(encoded.request.resource).path.should eq("/api/chat")
    encoded.framing.should eq(Crig::HttpClient::Framing::Whole)

    body = ollama_chat_body
    body["model"].as_s.should eq("qwen3")
    body["stream"].as_bool.should be_false
    body["messages"].as_a.first["content"].as_s.should eq("say hi")
  end

  it "asks for a stream and frames NDJSON when streamed" do
    encoded = ollama_chat_wire.encode(ollama_chat_request, Crig::Wire::Mode::Streaming)

    encoded.framing.should eq(Crig::HttpClient::Framing::Ndjson)
    ollama_chat_body(mode: Crig::Wire::Mode::Streaming)["stream"].as_bool.should be_true
  end

  it "sends the daemon's bearer only when the configuration carries one" do
    local = ollama_chat_wire.encode(ollama_chat_request, Crig::Wire::Mode::Unary)
    local.request.headers["Authorization"]?.should be_nil

    proxied_wire = WireUnderTest.new(
      Crig::Providers::Ollama::OllamaConfig.new.with_api_key("tok-ollama"),
      "qwen3",
    )
    proxied = proxied_wire.encode(ollama_chat_request, Crig::Wire::Mode::Unary)
    proxied.request.headers["Authorization"].should eq("Bearer tok-ollama")
  end

  it "stores the configuration and the model" do
    stored = JSON.parse(
      WireUnderTest.new(
        Crig::Providers::Ollama::OllamaConfig.new.with_api_key("tok-ollama"),
        "qwen3",
      ).to_json,
    )

    stored.as_h.keys.sort.should eq(%w[model provider])
    stored["provider"]["api_key"].as_s.should eq("[redacted]")
    stored["model"].as_s.should eq("qwen3")

    reloaded = WireUnderTest.from_json(stored.to_json)
    reloaded.model.should eq("qwen3")
    reloaded.provider.api_key.empty?.should be_true
  end
end

describe "Ollama's chat decoder" do
  it "streams text and ends on the done record with its usage" do
    response = ollama_chat_fold([
      ollama_record(content: "say "),
      ollama_record(content: "hi", done: true, done_reason: "stop", prompt_eval_count: 12_i64, eval_count: 3_i64),
    ])

    response.choice.first.text.not_nil!.text.should eq("say hi")
    response.usage.input_tokens.should eq(12)
    response.usage.output_tokens.should eq(3)
    response.usage.total_tokens.should eq(15)
    response.finish_reason.try(&.kind.stop?).should be_true
    response.model.should eq("qwen3")
    response.provider.should eq("ollama")
  end

  it "maps the daemon's length stop" do
    response = ollama_chat_fold([
      ollama_record(content: "trunc", done: true, done_reason: "length", prompt_eval_count: 5_i64, eval_count: 1_i64),
    ])

    response.finish_reason.try(&.kind.length?).should be_true
  end

  it "writes a thinking delta as reasoning sealed to Ollama" do
    response = ollama_chat_fold([
      ollama_record(thinking: "weigh it"),
      ollama_record(content: "hi", done: true, done_reason: "stop"),
    ])

    reasoning = response.choice.find { |part| part.kind.reasoning? }.not_nil!
    reasoning.reasoning.not_nil!.first_text.should eq("weigh it")
    reasoning.reasoning_issuer.not_nil!.name.should eq("ollama")
    response.choice.find { |part| part.kind.text? }.not_nil!.text.not_nil!.text.should eq("hi")
  end

  it "splits legacy thinking out of a terminal record's content" do
    response = ollama_chat_fold([
      ollama_record(
        content: "<think>weigh it</think>the answer",
        done: true,
        done_reason: "stop",
      ),
    ])

    reasoning = response.choice.find { |part| part.kind.reasoning? }.not_nil!
    reasoning.reasoning.not_nil!.first_text.should eq("weigh it")
    response.choice.find { |part| part.kind.text? }.not_nil!.text.not_nil!.text.should eq("the answer")
  end

  it "allows a qwen3 terminal record whose open marker the daemon dropped" do
    response = ollama_chat_fold([
      ollama_record(
        content: "weigh it\n</think>\n\nthe answer",
        done: true,
        done_reason: "stop",
        model: "qwen3:8b",
      ),
    ])

    response.choice.find { |part| part.kind.reasoning? }.not_nil!
      .reasoning.not_nil!.first_text.should eq("weigh it")
    response.choice.find { |part| part.kind.text? }.not_nil!.text.not_nil!.text.should eq("the answer")
  end

  it "buffers a tool call, minting an id only when the daemon sent none" do
    calls = %([{"function":{"name":"lookup_order","arguments":{"order_id":"A-1"}}}])
    response = ollama_chat_fold([
      ollama_record(tool_calls: calls, done: true, done_reason: "stop"),
    ])

    call = response.choice.find { |part| part.kind.tool_call? }.not_nil!.tool_call.not_nil!
    call.function.name.should eq("lookup_order")
    call.function.arguments["order_id"].as_s.should eq("A-1")
    # The daemon sent none, so rig minted one — never the tool's name.
    call.id.should_not eq("lookup_order")
    call.id.empty?.should be_false
  end

  it "treats a stream that ends without the done record as truncated" do
    expect_raises(Crig::ProviderError) do
      ollama_chat_fold([ollama_record(content: "half")])
    end
  end
end
