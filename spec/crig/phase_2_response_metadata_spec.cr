require "../spec_helper"

private struct Phase2HTTPResponse
  getter status_code : Int32
  getter body : String
  getter headers : HTTP::Headers

  def initialize(@status_code : Int32, @body : String, @headers : HTTP::Headers)
  end
end

private class Phase2GenericClient
  def initialize(@response : Phase2HTTPResponse)
  end

  def post_json(_path : String, _body : String) : Phase2HTTPResponse
    @response
  end
end

private class Phase2RawCaptureHook
  include Crig::AgentHook

  getter stream_raw : Array(JSON::Any) = [] of JSON::Any

  def on_event(ctx : Crig::HookContext, event : Crig::StepEvent) : Crig::Flow
    if event.stream_response_finish?
      if metadata = event.response_metadata
        @stream_raw << metadata.raw
      end
    end
    Crig::Flow.cont
  end
end

describe "v0.42 response metadata through AgentRun" do
  it "retains raw payload, provider, and all identity axes on the terminal response" do
    run = Crig::AgentRun.new(Crig::Completion::Message.user("hello"))
    run.next_step.call_model?.should be_true

    metadata = Crig::Completion::ResponseMetadata.new(
      "openai",
      JSON.parse(%({"id":"chatcmpl_123","model":"gpt-test"})),
      Crig::Completion::ResponseIdentity.new("chatcmpl_123", "req_123"),
    )
    run.model_response(Crig::ModelTurn.new(
      choice: [Crig::Completion::AssistantContent.text("hello")],
      response_metadata: metadata,
    ))

    response = run.next_step.response.not_nil!
    response.response_metadata.not_nil!.provider.should eq("openai")
    response.response_metadata.not_nil!.raw.should eq(JSON.parse(%({"id":"chatcmpl_123","model":"gpt-test"})))
    response.response_metadata.not_nil!.identity.provider_request_id.should eq("req_123")
    response.response_metadata.not_nil!.usage.is_reported?.should be_false
    response.completion_calls.first.raw.should eq(JSON.parse(%({"id":"chatcmpl_123","model":"gpt-test"})))
    response.completion_calls.first.response_id.should eq("chatcmpl_123")
  end

  it "labels OpenAI normalized responses at the provider boundary" do
    raw = %({"id":"chatcmpl_123","object":"chat.completion","created":1,"model":"gpt-test","choices":[{"index":0,"message":{"role":"assistant","content":"hello"},"finish_reason":"stop"}]})
    response = ChatNativeHistory.decode(ChatNativeHistory.wire(Crig::Providers::OpenAI::Wire::Dialects::OPENAI, "gpt-test"), [raw])

    response.origin.provider.should eq("openai")
    response.origin.api.as_str.should eq("openai.chat")
    response.provider.should eq("openai")
    response.raw.should eq(JSON.parse(raw))
    response.origin.response_id.should eq("chatcmpl_123")
    response.origin.response_id.should eq("chatcmpl_123")
    response.origin.response_model.should eq("gpt-test")
    response.finish_reason.not_nil!.kind.stop?.should be_true

    compatible_response = ChatNativeHistory.decode(ChatNativeHistory.wire(Crig::Providers::OpenAI::Wire::Dialects::TOGETHER, "gpt-test"), [raw])
    compatible_response.provider.should eq("together")
  end

  it "exposes normalized metadata to completion observers" do
    metadata = Crig::Completion::ResponseMetadata.new(
      "anthropic",
      JSON.parse(%({"id":"msg_123"})),
      Crig::Completion::ResponseIdentity.new(response_id: "msg_123", provider_request_id: "req_123"),
    )

    event = Crig::StepEvent.completion_response("hello", metadata, "hello")
    event.response_metadata.should eq(metadata)
    event.raw_response.should eq(%({"id":"msg_123"}))
  end

  it "keeps transport headers and request ID alongside normalized response metadata" do
    response = Crig::Completion::CompletionResponse(JSON::Any).new(
      [Crig::Completion::AssistantContent.text("hello")],
      Crig::Completion::Usage.new,
      JSON.parse(%({"id":"chatcmpl_123"})),
      provider: "openai",
    ).with_transport_metadata(HTTP::Headers{"x-request-id" => "req_123"}, %({"id":"chatcmpl_123"}))

    response.provider_request_id.should eq("req_123")
    response.metadata.headers.not_nil!["x-request-id"]?.should eq("req_123")
    response.metadata.raw_body.should eq(%({"id":"chatcmpl_123"}))
  end

  it "preserves error body and transport headers for a failed provider attempt" do
    error = Crig::ProviderError.from_http_response(
      429,
      %({"error":"rate limited"}),
    ).with_response_headers(HTTP::Headers{"x-request-id" => "req_retry_123"})

    error.provider_response_status.should eq(429)
    error.provider_response_body.should eq(%({"error":"rate limited"}))
    error.provider_response_headers.not_nil!["x-request-id"]?.should eq("req_retry_123")
  end

  it "attaches successful generic transport metadata before exposing a provider response" do
    raw_body = %({"id":"chatcmpl_123"})
    client = Phase2GenericClient.new(Phase2HTTPResponse.new(
      200,
      raw_body,
      HTTP::Headers{"x-request-id" => "req_transport_123"},
    ))

    response = Crig::Providers::Internal::GenericCompletionModel.send_completion_request(
      client,
      "/completion",
      "{}",
      "openai",
      "gpt-test",
      nil,
    ) do |_parsed|
      Crig::Completion::CompletionResponse(JSON::Any).new(
        [Crig::Completion::AssistantContent.text("hello")],
        Crig::Completion::Usage.new,
        JSON.parse(raw_body),
        provider: "openai",
      )
    end

    response.provider_request_id.should eq("req_transport_123")
    response.metadata.headers.not_nil!["x-request-id"]?.should eq("req_transport_123")
    response.metadata.raw_body.should eq(raw_body)
  end

  it "preserves a generic completion failure's request ID and headers when its provider declares the header contract" do
    client = Phase2GenericClient.new(Phase2HTTPResponse.new(
      429,
      %({"error":"rate limited"}),
      HTTP::Headers{"x-request-id" => "req_transport_429", "Retry-After" => "20"},
    ))

    error = expect_raises(Crig::ProviderError) do
      Crig::Providers::Internal::GenericCompletionModel.send_completion_request(
        client,
        "/completion",
        "{}",
        "openai",
        "gpt-test",
        nil,
        request_id_header: "x-request-id",
      ) { |_parsed| raise "the error response must not decode" }
    end

    error.kind.provider_response?.should be_true
    error.provider_response_status.should eq(429)
    error.provider_response_body.should eq(%({"error":"rate limited"}))
    error.provider_request_id.should eq("req_transport_429")
    error.provider_response_headers.not_nil!["Retry-After"].should eq("20")
  end

  it "retains the terminal provider record on streaming completion calls" do
    agent = Crig::AgentBuilder(FakeCompletionClientModel).new(FakeCompletionClientModel.new("gpt-test")).build

    result = agent.stream_prompt("hello").send_items
    call = result.items.compact_map(&.completion_call).first
    final = result.items.last.final_response.not_nil!

    call.raw.raw.should_not be_nil
    final.response_metadata.not_nil!.raw.should eq(call.raw)
  end

  it "exposes the streamed terminal record to response-finish hooks" do
    hook = Phase2RawCaptureHook.new
    agent = Crig::AgentBuilder(FakeCompletionClientModel).new(FakeCompletionClientModel.new("gpt-test")).build

    agent.stream_prompt("hello").with_hook(hook).send_items

    hook.stream_raw.size.should eq(1)
    hook.stream_raw.first.raw.should_not be_nil
  end

  it "records each retry attempt's own raw response and identity" do
    run = Crig::AgentRun.new(Crig::Completion::Message.user("hello"))
    run.max_turns = 2
    run.max_invalid_tool_call_retries = 1
    run.next_step.call_model?.should be_true

    first = Crig::Completion::ResponseMetadata.new(
      "openai",
      JSON.parse(%({"attempt":1})),
      Crig::Completion::ResponseIdentity.new(response_id: "resp_1"),
    )
    outcome = run.model_response(Crig::ModelTurn.new(
      choice: [Crig::Completion::AssistantContent.tool_call("tool_1", "missing", JSON.parse(%({})))],
      executable_tool_names: ["known"],
      allowed_tools: [] of String,
      response_metadata: first,
    ))
    outcome.kind.needs_resolution?.should be_true
    run.resolve_invalid_tool_call(Crig::InvalidToolCallHookAction.retry("use known")).kind.turn_retried?.should be_true
    run.next_step.call_model?.should be_true

    second = Crig::Completion::ResponseMetadata.new(
      "openai",
      JSON.parse(%({"attempt":2})),
      Crig::Completion::ResponseIdentity.new(response_id: "resp_2"),
    )
    run.model_response(Crig::ModelTurn.new(
      choice: [Crig::Completion::AssistantContent.text("done")],
      response_metadata: second,
    ))

    response = run.next_step.response.not_nil!
    response.completion_calls.map(&.raw).should eq([JSON.parse(%({"attempt":1})), JSON.parse(%({"attempt":2}))])
    response.completion_calls.map(&.response_id).should eq(["resp_1", "resp_2"])
  end

  it "serializes the normalized finish reason recorded on a completion call" do
    call = Crig::CompletionCall.new(
      0,
      Crig::Completion::Usage.new,
      finish_reason: Crig::Completion::FinishReason.from_wire("length"),
    )

    JSON.parse(call.to_json)["finish_reason"].as_s.should eq("length")
    Crig::CompletionCall.from_json(call.to_json).finish_reason.not_nil!.kind.length?.should be_true
  end
end
