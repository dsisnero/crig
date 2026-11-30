require "../../spec_helper"

# The Perplexity completion model on the v0.43 wire (upstream #2538): both
# modes drive `ChatWire` with Perplexity's dialect quirks (plain-text history
# with strict alternation, no tools or structured output, no usage chunk), so
# a preamble travels as a `system` message, the unary body carries no `stream`
# key, and a stream ends with the folded terminal record.
private def perplexity_wire_chat(&handler : JSON::Any -> NamedTuple(content_type: String, body: String))
  server = FakeOpenAIChatServer.new(&handler)
  http_server = server.http_server
  address = http_server.bind_tcp("127.0.0.1", 0)
  spawn { http_server.listen }

  client = Crig::Providers::Perplexity::Client.new(
    "test-key",
    "http://127.0.0.1:#{address.port}",
  )
  {server, http_server, client}
end

private def perplexity_wire_prompt : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(
    preamble: "be brief",
    chat_history: [Crig::Completion::Message.user("hello")],
  )
end

private def perplexity_wire_reply : String
  %({
    "id":"pplx_1","model":"sonar","object":"chat.completion","created":1,
    "choices":[{"index":0,"finish_reason":"stop","message":{"role":"assistant","content":"perplexity answer"}}],
    "usage":{"prompt_tokens":2,"completion_tokens":1,"total_tokens":3}
  })
end

describe Crig::Providers::Perplexity::CompletionModel do
  it "sends a preamble as a system message without a stream key" do
    server, http, client = perplexity_wire_chat do |_request|
      {content_type: "application/json", body: perplexity_wire_reply}
    end

    response = client.completion_model(Crig::Providers::Perplexity::SONAR).completion(perplexity_wire_prompt)

    posted = server.requests.first
    posted["messages"].as_a[0]["role"].as_s.should eq("system")
    posted["messages"].as_a[0]["content"].as_s.should eq("be brief")
    posted.as_h.has_key?("stream").should be_false
    response.choice.first.text.not_nil!.text.should eq("perplexity answer")
    response.provider.should eq("perplexity")
    response.raw_response["choices"].as_a.first["finish_reason"].as_s.should eq("stop")
    http.close
  end

  it "streams text with the terminal record the reply built" do
    server, http, client = perplexity_wire_chat do |_request|
      {
        content_type: "text/event-stream",
        body:         <<-SSE,
data: {"id":"pplx-stream","model":"sonar","object":"chat.completion.chunk","choices":[{"index":0,"delta":{"role":"assistant","content":"hello "}}]}

data: {"id":"pplx-stream","model":"sonar","object":"chat.completion.chunk","choices":[{"index":0,"delta":{"role":"assistant","content":"world"},"finish_reason":"stop"}],"usage":{"prompt_tokens":2,"completion_tokens":2,"total_tokens":4}}

data: [DONE]


SSE
      }
    end

    response = client.completion_model(Crig::Providers::Perplexity::SONAR_PRO).stream(perplexity_wire_prompt)
    items = [] of Crig::StreamedAssistantContent(Crig::Client::FinalCompletionResponse)
    response.each_item { |item| items << item }

    items.select(&.kind.text?).map(&.text.not_nil!.text).should eq(["hello ", "world"])
    response.stream_final.try(&.response_id).should eq("pplx-stream")
    final = response.stream_final.not_nil!
    # The stream's `raw` is the `chat.completion` body a unary reply is.
    final.raw["object"].as_s.should eq("chat.completion")
    final.finish_reason.try(&.kind.stop?).should be_true
    final.usage.total_tokens.should eq(4)
    # Perplexity reports usage without a `stream_options` chunk request.
    server.requests.first.as_h.has_key?("stream_options").should be_false
    http.close
  end
end
