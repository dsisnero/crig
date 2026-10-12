require "../../../../spec_helper"
require "socket"

module Crig::Providers::OpenAI
  # Serves one refused websocket upgrade with the given status, headers and
  # body, mirroring upstream `tests/websocket_handshake_rejection.rs`.
  def self.serve_refusal(status : String, headers : Array(Tuple(String, String)), body : String) : Int32
    server = TCPServer.new("127.0.0.1", 0)
    port = server.local_address.port

    spawn do
      if socket = server.accept?
        begin
          socket.read_timeout = 5.seconds
          while (line = socket.gets) && !line.empty?
          end

          socket.print "HTTP/1.1 #{status}\r\n"
          socket.print "content-length: #{body.bytesize}\r\n"
          headers.each { |(name, value)| socket.print "#{name}: #{value}\r\n" }
          socket.print "connection: close\r\n\r\n"
          socket.print body
          socket.flush
        rescue IO::Error
          # The client may close first; the refusal is already implicit.
        ensure
          socket.close rescue nil
        end
      end
    end

    port
  end

  def self.refused_upgrade(port : Int32, model : String = "gpt-5.4") : Crig::Completion::CompletionError
    client = Client.new("sk-invalid-key", "http://127.0.0.1:#{port}/v1")
    begin
      client.responses_websocket(model)
      raise "the refused upgrade should not connect"
    rescue error : Crig::Completion::CompletionError
      error
    end
  end
end

describe Crig::Providers::OpenAI::ResponsesWebSocketSession do
  rejection_body = %({"error":{"message":"Incorrect API key provided: sk-inval***-key.","type":"invalid_request_error","code":"invalid_api_key","param":null},"status":401})

  it "keeps a refused upgrade's status, body and request id" do
    port = Crig::Providers::OpenAI.serve_refusal(
      "401 Unauthorized",
      [{"x-request-id", "req_websocket_live_1"}],
      rejection_body
    )

    error = Crig::Providers::OpenAI.refused_upgrade(port)

    error.provider_response_status.should eq(401)
    error.provider_response_body.should eq(rejection_body)
    error.provider_request_id.should eq("req_websocket_live_1")
    response_json = JSON.parse(error.provider_response_body.not_nil!)
    response_json["error"]["code"].as_s.should eq("invalid_api_key")
  end

  it "keeps a rate-limited upgrade's backoff headers" do
    body = %({"error":{"message":"Rate limit reached","code":"rate_limit_exceeded"}})
    port = Crig::Providers::OpenAI.serve_refusal(
      "429 Too Many Requests",
      [
        {"x-request-id", "req_websocket_live_2"},
        {"retry-after", "20"},
        {"x-ratelimit-remaining", "0"},
      ],
      body
    )

    error = Crig::Providers::OpenAI.refused_upgrade(port)

    error.provider_response_status.should eq(429)
    error.provider_response_body.should eq(body)
    headers = error.provider_response_headers
    headers.should_not be_nil
    headers.try(&.["retry-after"]).should eq("20")
    headers.try(&.["x-ratelimit-remaining"]).should eq("0")
  end

  it "reports no provider response when the connection never reached a provider" do
    server = TCPServer.new("127.0.0.1", 0)
    port = server.local_address.port
    server.close

    error = Crig::Providers::OpenAI.refused_upgrade(port)

    error.provider_response_status.should be_nil
    error.provider_response_body.should be_nil
    error.provider_request_id.should be_nil
  end
end
