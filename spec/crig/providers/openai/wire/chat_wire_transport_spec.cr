require "../../../../spec_helper"

# The Chat wire over the HTTP transport (upstream `driver::Model` over
# `driver::http_transport`, #2538): the wire's encoded request reaches the
# HTTP client, and the reply it brings back folds through the same decoder
# whichever shape the provider sends. This is the wiring the provider client
# will move onto; the wire and the transport are exercised together so a
# change on either side cannot drift.
private def transport_chat_wire(
  client : HttpTransportSpecClient,
) : Crig::Driver::Model(
  Crig::Providers::OpenAI::Wire::Chat::ChatWire,
  Crig::Driver::HttpTransport(HttpTransportSpecClient),
)
  Crig::Driver::Model.new(
    Crig::Providers::OpenAI::Wire::Chat::ChatWire.new(
      provider: "openai",
      model: "gpt-4.1-nano",
      headers: {"Authorization" => "Bearer test-key"},
      request_id_header: "x-request-id",
    ),
    Crig::Driver::HttpTransport.new(client),
  )
end

private def transport_chat_request : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(
    chat_history: [Crig::Completion::Message.user("Reply with exactly the single word: pong")],
    temperature: 0.0,
    max_tokens: 16,
  )
end

private def transport_text(response : Crig::Completion::CompletionResponse(JSON::Any)) : String
  response.choice.compact_map { |part| part.kind.text? ? part.text.try(&.text) : nil }.join
end

private def transport_whole_reply : String
  %({"id":"chatcmpl-1","object":"chat.completion","model":"gpt-4.1-nano",) +
    %("choices":[{"index":0,"message":{"role":"assistant","content":"pong"},) +
    %("finish_reason":"stop"}],"usage":{"prompt_tokens":3,"completion_tokens":1,"total_tokens":4}})
end

describe "Chat wire over the HTTP transport (v0.43)" do
  it "sends the wire's request and folds a whole reply" do
    client = HttpTransportSpecClient.new(
      body: transport_whole_reply.to_slice,
      headers: HTTP::Headers{"Content-Type" => "application/json", "x-request-id" => "req_1"},
    )

    response = transport_chat_wire(client).call(transport_chat_request)

    sent = client.unary_requests[0]
    sent.method.should eq("POST")
    sent.resource.should eq("/v1/chat/completions")
    sent.headers["Authorization"]?.should eq("Bearer test-key")
    sent.headers["Content-Type"]?.should eq("application/json")
    JSON.parse(String.new(client.unary_bodies[0]))["model"].as_s.should eq("gpt-4.1-nano")

    transport_text(response).should eq("pong")
    response.provider.should eq("openai")
    response.provider_request_id.should eq("req_1")
    response.usage.total_tokens.should eq(4)
    response.raw_response.as_h.has_key?("id").should be_true
  end

  it "folds the same turn from a streamed reply" do
    chunks = [
      %(data: {"id":"c1","object":"chat.completion.chunk","model":"gpt-4.1-nano",) +
      %("choices":[{"index":0,"delta":{"role":"assistant","content":"po"}}]}\n\n),
      %(data: {"id":"c1","object":"chat.completion.chunk","model":"gpt-4.1-nano",) +
      %("choices":[{"index":0,"delta":{"content":"ng"},"finish_reason":"stop"}]}\n\n),
      %(data: [DONE]\n\n),
    ].map(&.to_slice)
    client = HttpTransportSpecClient.new(
      chunks: chunks,
      streaming_headers: HTTP::Headers{"Content-Type" => "text/event-stream", "x-request-id" => "req_2"},
    )

    response = transport_chat_wire(client).stream(transport_chat_request).finish

    client.streaming_requests.size.should eq(1)
    transport_text(response).should eq("pong")
    response.provider_request_id.should eq("req_2")
  end

  it "reports a reply the transport rejected as the reply it was" do
    body = %({"error":{"message":"bad key"}})
    client = HttpTransportSpecClient.new(
      body: body.to_slice,
      status: 401,
      headers: HTTP::Headers{"Content-Type" => "application/json", "x-request-id" => "req_3"},
    )

    error = expect_raises(Crig::ProviderError) do
      transport_chat_wire(client).call(transport_chat_request)
    end

    # The driver hands the transport's unified error through unchanged.
    error.kind.should eq(Crig::ErrorKind::ProviderResponse)
    error.provider_response_status.should eq(401)
    error.provider_response_body.should eq(body)
    error.provider_request_id.should eq("req_3")
  end
end
