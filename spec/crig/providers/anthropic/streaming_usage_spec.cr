require "../../../spec_helper"

module Crig::Providers::Anthropic
  describe "streaming usage" do
    it "carries the per-TTL cache creation split from message start to the terminal response" do
      http_server = HTTP::Server.new do |context|
        context.response.content_type = "text/event-stream"
        context.response.print <<-SSE
data: {"type":"message_start","message":{"id":"msg_usage_1","role":"assistant","content":[],"model":"claude-sonnet-4-6","stop_reason":null,"stop_sequence":null,"usage":{"input_tokens":3,"output_tokens":1,"cache_creation_input_tokens":9702,"cache_read_input_tokens":0,"cache_creation":{"ephemeral_1h_input_tokens":9366,"ephemeral_5m_input_tokens":336}}}}

data: {"type":"message_delta","delta":{"stop_reason":"end_turn","stop_sequence":null},"usage":{"output_tokens":7,"input_tokens":3,"cache_creation_input_tokens":9702,"cache_read_input_tokens":0}}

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

      client = Client.new("test-key", "http://127.0.0.1:#{address.port}")
      response = client.completion_model(CLAUDE_3_5_SONNET)
        .stream(Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hello").build)

      response.each_item { |_| }

      terminal = response.to_completion_response
      terminal.usage.cache_creation_input_tokens.should eq(9702_i64)
      terminal.usage.cached_input_tokens.should eq(0_i64)
      terminal.usage.total_tokens.should eq(9712_i64)

      raw_usage = terminal.raw_response.as(StreamingCompletionResponse).usage
      cache_creation = raw_usage.cache_creation.not_nil!
      cache_creation.ephemeral_1h_input_tokens.should eq(9366_i64)
      cache_creation.ephemeral_5m_input_tokens.should eq(336_i64)

      http_server.close
    end
  end
end
