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

    # A terminal `message_delta` that reports only `output_tokens` (an older
    # Anthropic shape and the shape of some Messages gateways) must keep
    # `message_start`'s cache counters, so input still counts the cached
    # prefix: 10 uncached, 6 read, 4 written (upstream #2631).
    it "keeps message_start cache counters across an output-only terminal delta" do
      http_server = HTTP::Server.new do |context|
        context.response.content_type = "text/event-stream"
        context.response.print <<-SSE
data: {"type":"message_start","message":{"id":"msg_1","role":"assistant","content":[],"model":"claude-sonnet-4-6","stop_reason":null,"stop_sequence":null,"usage":{"input_tokens":10,"output_tokens":0,"cache_creation_input_tokens":4,"cache_read_input_tokens":6,"cache_creation":{"ephemeral_1h_input_tokens":3,"ephemeral_5m_input_tokens":1}}}}

data: {"type":"message_delta","delta":{"stop_reason":"end_turn","stop_sequence":null},"usage":{"output_tokens":3}}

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
      terminal.usage.input_tokens.should eq(20_i64)
      terminal.usage.cache_creation_input_tokens.should eq(4_i64)
      terminal.usage.cached_input_tokens.should eq(6_i64)
      terminal.usage.output_tokens.should eq(3_i64)
      terminal.usage.total_tokens.should eq(23_i64)

      raw_usage = terminal.raw_response.as(StreamingCompletionResponse).usage
      raw_usage.cache_creation_input_tokens.should eq(4_i64)
      raw_usage.cache_read_input_tokens.should eq(6_i64)
      raw_usage.cache_creation.not_nil!.ephemeral_1h_input_tokens.should eq(3_i64)

      http_server.close
    end

    # An explicit terminal zero is authoritative over `message_start`'s counts.
    it "lets an explicit terminal zero override message_start cache counters" do
      http_server = HTTP::Server.new do |context|
        context.response.content_type = "text/event-stream"
        context.response.print <<-SSE
data: {"type":"message_start","message":{"id":"msg_1","role":"assistant","content":[],"model":"claude-sonnet-4-6","stop_reason":null,"stop_sequence":null,"usage":{"input_tokens":10,"output_tokens":0,"cache_creation_input_tokens":4,"cache_read_input_tokens":6}}}

data: {"type":"message_delta","delta":{"stop_reason":"end_turn","stop_sequence":null},"usage":{"output_tokens":3,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}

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
      terminal.usage.cache_creation_input_tokens.should eq(0_i64)
      terminal.usage.cached_input_tokens.should eq(0_i64)
      terminal.usage.input_tokens.should eq(10_i64)
      terminal.usage.total_tokens.should eq(13_i64)

      http_server.close
    end
  end
end
