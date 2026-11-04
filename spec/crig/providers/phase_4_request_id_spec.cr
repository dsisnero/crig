require "../../spec_helper"

private def phase_4_request_id_server(header : String)
  http_server = HTTP::Server.new do |context|
    context.response.status_code = 429
    context.response.headers[header] = "req_phase_4"
    context.response.headers["Retry-After"] = "11"
    context.response.content_type = "application/json"
    context.response.print(%({"error":{"message":"rate limited"}}))
  end
  address = http_server.bind_tcp("127.0.0.1", 0)
  spawn { http_server.listen }
  {http_server, "http://127.0.0.1:#{address.port}"}
end

private def expect_phase_4_request_id(error : Crig::Completion::CompletionError | Crig::ProviderError)
  error.kind.provider_response?.should be_true
  error.provider_response_status.should eq(429)
  error.provider_response_body.should eq(%({"error":{"message":"rate limited"}}))
  error.provider_response_headers.not_nil!["Retry-After"].should eq("11")
  error.provider_request_id.should eq("req_phase_4")
end

describe "Phase 4 provider request IDs" do
  it "preserves Anthropic request-id on failed completion requests" do
    http_server, base_url = phase_4_request_id_server("request-id")
    client = Crig::Providers::Anthropic::Client.new("test-key", base_url)

    error = expect_raises(Crig::Completion::CompletionError) do
      client.completion_model(Crig::Providers::Anthropic::CLAUDE_3_5_SONNET)
        .completion(Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hello").build)
    end

    expect_phase_4_request_id(error)
    http_server.close
  end

  it "preserves OpenAI Responses and Chat x-request-id on failed completions" do
    http_server, base_url = phase_4_request_id_server("x-request-id")
    client = Crig::Providers::OpenAI::Client.new("test-key", "#{base_url}/v1")

    # The Responses API is still a legacy adapter; the Chat wire already
    # reports the unified error.
    responses_error = expect_raises(Crig::Completion::CompletionError) do
      client.completion_model(Crig::Providers::OpenAI::GPT_4O)
        .completion(Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hello").build)
    end
    expect_phase_4_request_id(responses_error)

    chat_error = expect_raises(Crig::ProviderError) do
      client.completions_api.completion_model(Crig::Providers::OpenAI::GPT_4O)
        .completion(Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hello").build)
    end
    expect_phase_4_request_id(chat_error)
    http_server.close
  end

  it "preserves Groq x-request-id on failed streaming completions" do
    http_server, base_url = phase_4_request_id_server("x-request-id")
    client = Crig::Providers::Groq::Client.new("test-key", base_url)

    error = expect_raises(Crig::ProviderError) do
      client.completion_model(Crig::Providers::Groq::LLAMA_3_1_8B_INSTANT)
        .stream(Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hello").build)
    end

    expect_phase_4_request_id(error)
    http_server.close
  end
end
