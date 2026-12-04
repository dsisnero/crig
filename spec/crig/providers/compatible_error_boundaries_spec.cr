require "../../spec_helper"

# Phase 4 — the compatible adapters' tail speaks the unified error
# (`plans/v43.md`, "Retiring `CompletionError`", slice 1).
#
# Each cell pins the classification of a failure these adapters used to raise
# as the retired `Crig::Completion::CompletionError` (now deleted): a reply
# whose shape does not answer the request is `ProviderError.response`, a provider's own words without a
# preserved reply are `ProviderError.provider`, a request the adapter cannot
# build is `ProviderError.request`, and a non-success reply is the preserved
# `ProviderResponse` carrying its status, body, headers and request id.
private def phase_4_reply_server(status : Int32, body : String, header : String? = nil)
  http_server = HTTP::Server.new do |context|
    context.response.status_code = status
    context.response.headers["Retry-After"] = "11"
    context.response.headers["x-request-id"] = "req_compatible" if header
    context.response.content_type = "application/json"
    context.response.print(body)
  end
  address = http_server.bind_tcp("127.0.0.1", 0)
  spawn { http_server.listen }
  {http_server, "http://127.0.0.1:#{address.port}"}
end

private def phase_4_failed_reply_server(header : String? = nil)
  phase_4_reply_server(429, %({"error":{"message":"rate limited"}}), header)
end

private def expect_phase_4_preserved_reply(error : Crig::ProviderError, request_id : String? = nil)
  error.kind.provider_response?.should be_true
  error.provider_response_status.should eq(429)
  error.provider_response_body.should eq(%({"error":{"message":"rate limited"}}))
  error.provider_response_headers.not_nil!["Retry-After"].should eq("11")
  error.retryable?.should be_true
  error.provider_request_id.should eq(request_id)
end

private def phase_4_prompt
  Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hello").build
end

# A client surface the shared completion helper can drive: it only ever calls
# `post_json(path, body)` before a failure is raised.
private class Phase4StubClient
  def initialize(@response : HTTP::Client::Response)
  end

  def post_json(path : String, body : String) : HTTP::Client::Response
    @response
  end
end

describe "Phase 4 compatible adapter failures" do
  it "classifies Mira replies without content through the shared wire" do
    {
      %({"id":"resp_1","object":"chat.completion","choices":[]}) => "Response contained no choices",
    }.each do |body, message|
      error = expect_raises(Crig::ProviderError, message) { chat_unary(body, quirks: Crig::Providers::OpenAI::Wire::Chat::Quirks.mira, name: "mira") }
      error.kind.response?.should be_true
      error.retryable?.should be_false
    end
    empty = %({"object":"chat.completion","choices":[{"index":0,"message":{"role":"assistant","content":null},"finish_reason":"stop"}]})
    response = chat_unary(empty, quirks: Crig::Providers::OpenAI::Wire::Chat::Quirks.mira, name: "mira")
    response.choice.should be_empty
    response.finish_reason.try(&.kind.stop?).should be_true
  end

  it "preserves a Mira listing reply the provider refused" do
    http_server, base_url = phase_4_failed_reply_server
    client = Crig::Providers::OpenAI::OpenAIConfig.with_key(Crig::Providers::OpenAI::Wire::Dialects::MIRA, "key").with_base_url(base_url).client

    error = expect_raises(Crig::ProviderError) { client.list_models }

    expect_phase_4_preserved_reply(error)
    http_server.close
  end

  it "preserves a Mira streamed reply the provider refused" do
    http_server, base_url = phase_4_failed_reply_server
    client = Crig::Providers::OpenAI::OpenAIConfig.with_key(Crig::Providers::OpenAI::Wire::Dialects::MIRA, "key").with_base_url(base_url).client

    error = expect_raises(Crig::ProviderError) do
      client.completion("mira-1").stream(phase_4_prompt).finish
    end

    expect_phase_4_preserved_reply(error)
    http_server.close
  end

  it "classifies a DeepSeek reply that does not answer the request as a response failure" do
    no_choices = expect_raises(Crig::ProviderError, /Response contained no choices/) do
      chat_unary(
        %({"id":"resp_1","object":"chat.completion","model":"deepseek-chat","choices":[],"usage":{"prompt_tokens":1,"completion_tokens":1,"total_tokens":2}}),
        quirks: Crig::Providers::OpenAI::Wire::Chat::Quirks.deepseek,
        name: "deepseek",
      )
    end
    no_choices.kind.response?.should be_true

    # An empty answer decodes as a turn with no text; the runtime is what
    # refuses to take it as a completion.
    empty = chat_unary(
      %({"id":"resp_1","object":"chat.completion","model":"deepseek-chat","choices":[{"finish_reason":"stop","index":0,"logprobs":null,"message":{"role":"assistant","content":""}}],"usage":{"prompt_tokens":1,"completion_tokens":1,"total_tokens":2}}),
      quirks: Crig::Providers::OpenAI::Wire::Chat::Quirks.deepseek,
      name: "deepseek",
    )
    empty.text.should eq("")
    Crig::Completion.turn_delivered_no_answer(empty.choice).should be_true
  end

  it "classifies a Hyperbolic reply with nothing in it as the shared empty-response failure" do
    response = Crig::Providers::Hyperbolic::CompletionResponse.from_json(%({
      "id":"resp_1","object":"chat.completion","created":1,"model":"hyperbolic-1",
      "choices":[{"index":0,"message":{"role":"assistant","content":""},"finish_reason":"stop"}]
    }))

    error = expect_raises(Crig::ProviderError, /no message or tool call/) do
      response.to_completion_response
    end

    error.kind.response?.should be_true
    error.message.not_nil!.should contain(Crig::Completion::EMPTY_RESPONSE_ERROR)
  end

  it "refuses a Groq request it cannot build" do
    format_error = expect_raises(Crig::ProviderError, /Unsupported Groq reasoning format: verbose/) do
      Crig::Providers::Groq::GroqAdditionalParameters.from_json_value(JSON.parse(%({"reasoning_format":"verbose"})))
    end
    format_error.kind.request?.should be_true

    parsed = Crig::Providers::Groq::GroqAdditionalParameters.from_json_value(JSON.parse(%({"reasoning_format":"parsed","include_reasoning":true})))
    parsed.reasoning_format.should eq(Crig::Providers::Groq::ReasoningFormat::Parsed)
    parsed.include_reasoning.should be_true
  end

  it "preserves a Copilot Responses refusal with the editor envelope's request id" do
    http_server, base_url = phase_4_failed_reply_server(header: "x-request-id")
    client = Crig::Providers::Copilot::Client.new("token", base_url)

    error = expect_raises(Crig::ProviderError) do
      client.completion_model(Crig::Providers::Copilot::GPT_5_3_CODEX).completion(phase_4_prompt)
    end

    expect_phase_4_preserved_reply(error, "req_compatible")
    http_server.close
  end

  it "keeps the request id an adapter names on the shared completion helper's failure" do
    response = HTTP::Client::Response.new(
      429,
      body: %({"error":{"message":"rate limited"}}),
      headers: HTTP::Headers{"x-request-id" => "req_helper", "Retry-After" => "11"},
    )

    error = expect_raises(Crig::ProviderError) do
      Crig::Providers::Internal::GenericCompletionModel.send_completion_request(
        Phase4StubClient.new(response), "/v1/chat/completions", "{}", "probe", "probe-model", nil,
        request_id_header: "x-request-id",
      ) do |parsed|
        Crig::Completion::CompletionResponse(JSON::Any).new(
          [] of Crig::Completion::AssistantContent,
          Crig::Completion::Usage.new,
          parsed,
        )
      end
    end

    error.kind.provider_response?.should be_true
    error.provider_response_status.should eq(429)
    error.provider_response_headers.not_nil!["Retry-After"].should eq("11")
    error.provider_request_id.should eq("req_helper")
  end
end
