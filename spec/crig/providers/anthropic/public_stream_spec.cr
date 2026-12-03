require "../../../support/anthropic_native"

describe "public native Messages streaming" do
  it "parses anthropic streaming responses with reasoning and tool calls" do
    requests = [] of JSON::Any
    http_server = HTTP::Server.new do |context|
      requests << JSON.parse(context.request.body.not_nil!.gets_to_end)
      context.response.content_type = "text/event-stream"
      context.response.print <<-SSE
data: {"type":"message_start","message":{"id":"msg_stream_1","role":"assistant","content":[],"model":"claude-3-5-sonnet-latest","stop_reason":null,"stop_sequence":null,"usage":{"input_tokens":7,"output_tokens":0}}}

data: {"type":"content_block_start","index":0,"content_block":{"type":"thinking","thinking":"","signature":null}}

data: {"type":"content_block_delta","index":0,"delta":{"type":"thinking_delta","thinking":"Analyzing..."}}

data: {"type":"content_block_delta","index":0,"delta":{"type":"signature_delta","signature":"sig123"}}

data: {"type":"content_block_stop","index":0}

data: {"type":"content_block_start","index":1,"content_block":{"type":"tool_use","id":"tool_123","name":"lookup_weather","input":{}}}

data: {"type":"content_block_delta","index":1,"delta":{"type":"input_json_delta","partial_json":"{\\"city\\":\\"Paris\\"}"}}

data: {"type":"content_block_stop","index":1}

data: {"type":"content_block_delta","index":2,"delta":{"type":"text_delta","text":"Final answer"}}

data: {"type":"message_delta","delta":{"stop_reason":"end_turn","stop_sequence":null},"usage":{"output_tokens":5}}

data: {"type":"message_stop"}

SSE
    end

    begin
      address = http_server.bind_tcp("127.0.0.1", 0)
    rescue ex : Socket::BindError
      ex.to_s.should contain("Operation not permitted")
      http_server.close
      next
    end
    spawn { http_server.listen }

    client = Crig::Providers::Anthropic::Client.new("test-key", "http://127.0.0.1:#{address.port}")
    response = client.completion_model(Crig::Providers::Anthropic::CLAUDE_SONNET_4_6)
      .stream(Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hello").build)

    items = [] of Crig::Streaming::Item(Crig::Streaming::StreamEvent)
    response.each_item { |item| items << item }

    events = items.compact_map(&.event)
    events.select(&.event.text?).map(&.text).should eq(["Final answer"])
    events.select(&.event.reasoning?).map(&.text).should eq(["Analyzing..."])
    normalized = response.finish
    normalized.choice[0].native_item.not_nil!["signature"].as_s.should eq("sig123")
    normalized.choice[1].tool_call.not_nil!.function.arguments["city"].as_s.should eq("Paris")
    normalized.usage.output_tokens.should eq(5_i64)
    normalized.provider.should eq("anthropic")
    normalized.origin.response_id.should eq("msg_stream_1")
    normalized.finish_reason.not_nil!.kind.tool_calls?.should be_true
    normalized.usage.total_tokens.should eq(12_i64)
    requests.first["stream"].as_bool.should be_true

    http_server.close
  end
end
