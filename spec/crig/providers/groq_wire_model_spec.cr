require "../../spec_helper"

# The Groq completion model's unary path on the v0.43 wire (upstream #2538):
# `completion` drives `ChatWire` with Groq's dialect quirks, so one turn
# normalizes the way a stream of the same turn does — including the hidden
# reasoning the legacy unary conversion dropped — while the dialect's rules
# (legacy output cap, compound-tool rewrite, reasoning stripped from replayed
# assistant turns) stay in the wire's `BodyRewrite`.
private def groq_wire_chat(&handler : JSON::Any -> NamedTuple(content_type: String, body: String))
  server = FakeOpenAIChatServer.new(&handler)
  http_server = server.http_server
  address = http_server.bind_tcp("127.0.0.1", 0)
  spawn { http_server.listen }

  client = Crig::Providers::Groq::Client.new(
    "test-key",
    "http://127.0.0.1:#{address.port}/v1",
  )
  {server, http_server, client}
end

private def groq_wire_prompt : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(
    chat_history: [Crig::Completion::Message.user("think first")],
  )
end

describe Crig::Providers::Groq::CompletionModel do
  it "keeps the hidden reasoning a unary reply carries" do
    _server, http, client = groq_wire_chat do |_request|
      {
        content_type: "application/json",
        body:         %({
          "id":"gen_1","object":"chat.completion","created":1,"model":"llama-3.3-70b-versatile",
          "choices":[{"index":0,"finish_reason":"stop","message":{
            "role":"assistant","content":"the answer","reasoning_content":"private chain"
          }}],
          "usage":{"prompt_tokens":3,"completion_tokens":2,"total_tokens":5}
        }),
      }
    end

    response = client.completion_model("llama-3.3-70b-versatile").completion(groq_wire_prompt)
    reasoning = response.choice.find(&.kind.reasoning?)

    reasoning.should_not be_nil
    reasoning.not_nil!.reasoning.not_nil!.display_text.should eq("private chain")
    response.provider.should eq("groq")
    response.raw_response["choices"].as_a.first["finish_reason"].as_s.should eq("stop")
    http.close
  end

  it "spells the output cap with the legacy field for its dialect" do
    server, http, client = groq_wire_chat do |_request|
      {content_type: "application/json", body: %({"choices":[{"index":0,"message":{"role":"assistant","content":"ok"}}]})}
    end

    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [Crig::Completion::Message.user("hi")],
      max_tokens: 16,
    )
    client.completion_model("llama-3.3-70b-versatile").completion(request)

    body = server.requests.first
    body.as_h.has_key?("max_tokens").should be_true
    body.as_h.has_key?("max_completion_tokens").should be_false
    http.close
  end
end
