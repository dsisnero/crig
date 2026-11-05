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
  it "classifies a Mira reply that does not answer the request as a response failure" do
    no_choices = expect_raises(Crig::ProviderError, /Response contained no choices/) do
      Crig::Providers::Mira::CompletionResponse.from_json_value(JSON.parse(%({
        "id":"resp_1","object":"chat.completion","created":1,"model":"mira-1","choices":[]
      }))).to_crig_response
    end
    no_choices.kind.response?.should be_true
    no_choices.retryable?.should be_false

    no_text = expect_raises(Crig::ProviderError, /Response contained no text/) do
      Crig::Providers::Mira::CompletionResponse
        .new(Crig::Providers::Mira::CompletionResponse::Kind::Simple)
        .to_crig_response
    end
    no_text.kind.response?.should be_true

    role = expect_raises(Crig::ProviderError, /Unsupported message role: tool/) do
      Crig::Providers::Mira::RawMessage.new("tool", "result").to_core_message
    end
    role.kind.response?.should be_true
  end

  it "preserves a Mira listing reply the provider refused" do
    http_server, base_url = phase_4_failed_reply_server
    client = Crig::Providers::Mira::Client.new("key", base_url)

    error = expect_raises(Crig::ProviderError) { client.list_models }

    expect_phase_4_preserved_reply(error)
    http_server.close
  end

  it "preserves a Mira streamed reply the provider refused" do
    http_server, base_url = phase_4_failed_reply_server
    client = Crig::Providers::Mira::Client.new("key", base_url)

    error = expect_raises(Crig::ProviderError) do
      client.completion_model("mira-1").stream(phase_4_prompt)
    end

    expect_phase_4_preserved_reply(error)
    http_server.close
  end

  it "reports a DeepSeek error envelope as the provider's words" do
    http_server, base_url = phase_4_reply_server(200, %({"message":"upstream exploded"}))
    client = Crig::Providers::DeepSeek::Client.new("key", base_url)

    error = expect_raises(Crig::ProviderError, /upstream exploded/) do
      client.completion_model("deepseek-chat").completion(phase_4_prompt)
    end

    error.kind.provider?.should be_true
    error.provider_response_body.should be_nil
    http_server.close
  end

  it "preserves a DeepSeek streamed reply the provider refused" do
    http_server, base_url = phase_4_failed_reply_server
    client = Crig::Providers::DeepSeek::Client.new("key", base_url)

    error = expect_raises(Crig::ProviderError) do
      client.completion_model("deepseek-chat").stream(phase_4_prompt)
    end

    expect_phase_4_preserved_reply(error)
    http_server.close
  end

  it "classifies a DeepSeek reply that does not answer the request as a response failure" do
    no_choices = expect_raises(Crig::ProviderError, /Response contained no choices/) do
      Crig::Providers::DeepSeek::CompletionResponse.from_json_value(JSON.parse(%({
        "choices":[],
        "usage":{"prompt_tokens":1,"completion_tokens":1,"total_tokens":2}
      }))).to_crig_response
    end
    no_choices.kind.response?.should be_true

    empty = expect_raises(Crig::ProviderError, /no message or tool call/) do
      Crig::Providers::DeepSeek::CompletionResponse.from_json_value(JSON.parse(%({
        "choices":[{"finish_reason":"stop","index":0,"logprobs":null,"message":{"role":"assistant","content":""}}],
        "usage":{"prompt_tokens":1,"completion_tokens":1,"total_tokens":2}
      }))).to_crig_response
    end
    empty.kind.response?.should be_true
    empty.message.not_nil!.should contain(Crig::Completion::EMPTY_RESPONSE_ERROR)

    tool_type = expect_raises(Crig::ProviderError, /Unknown DeepSeek tool type: search/) do
      Crig::Providers::DeepSeek::ToolType.from_wire("search")
    end
    tool_type.kind.response?.should be_true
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
    unsupported_format = Crig::Completion::Request::CompletionRequest.new(
      Crig::OneOrMany(Crig::Completion::Message).one(Crig::Completion::Message.user("hello")),
      additional_params: JSON.parse(%({"reasoning_format":"verbose"})),
    )

    format_error = expect_raises(Crig::ProviderError, /Unsupported Groq reasoning format: verbose/) do
      Crig::Providers::Groq::GroqCompletionRequest.from_request("openai/gpt-oss-120b", unsupported_format)
    end
    format_error.kind.request?.should be_true

    specific = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hello")
      .tool_choice(Crig::Completion::ToolChoice.specific(["add"]))
      .build

    choice_error = expect_raises(Crig::ProviderError, /Groq does not support specific function tool choice/) do
      Crig::Providers::Groq::GroqCompletionRequest.from_request("openai/gpt-oss-120b", specific)
    end
    choice_error.kind.request?.should be_true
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
