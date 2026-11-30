require "../../spec_helper"

# Azure on the v0.43 wire (upstream #2538): the provider is upstream's `AZURE`
# dialect (`azure.openai`), whose routing puts the *deployment* in the URL
# (`{endpoint}/openai/deployments/{deployment}/chat/completions?api-version=…`)
# and pins it to the handle, so a per-request model override changes the body
# but never which endpoint answers. Azure's credential is an `api-key` header
# (an Entra token travels as a bearer), and both modes fold through the same
# decoder, so a stream now carries the terminal record and the chunk id.
private def azure_wire_server(
  path : String,
  &handler : JSON::Any -> NamedTuple(content_type: String, body: String, status_code: Int32?)
)
  server = FakeAzureJsonServer.new(path, &handler)
  http_server = server.http_server
  address = http_server.bind_tcp("127.0.0.1", 0)
  spawn { http_server.listen }

  client = Crig::Providers::Azure::Client.new(
    Crig::Providers::Azure::AzureOpenAIAuth.api_key("azure-key"),
    "http://127.0.0.1:#{address.port}",
  )
  {server, http_server, client}
end

private def azure_wire_chat_path(deployment : String) : String
  "/openai/deployments/#{deployment}/chat/completions?api-version=#{Crig::Providers::Azure::DEFAULT_API_VERSION}"
end

private def azure_wire_prompt : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(
    chat_history: [Crig::Completion::Message.user("hello")],
  )
end

describe Crig::Providers::Azure::CompletionModel do
  it "posts a unary turn against the deployment endpoint the handle names" do
    server, http, client = azure_wire_server(azure_wire_chat_path(Crig::Providers::Azure::GPT_4O)) do |_request|
      {
        content_type: "application/json",
        body:         %({
          "id":"chatcmpl-azure","object":"chat.completion","created":1,"model":"gpt-4o",
          "choices":[{"index":0,"finish_reason":"stop","message":{"role":"assistant","content":"azure answer"}}],
          "usage":{"prompt_tokens":2,"completion_tokens":1,"total_tokens":3}
        }),
        status_code: nil,
      }
    end

    response = client.completion_model(Crig::Providers::Azure::GPT_4O).completion(azure_wire_prompt)

    posted = server.requests.first
    posted["model"].as_s.should eq(Crig::Providers::Azure::GPT_4O)
    posted["messages"][0]["role"].as_s.should eq("user")
    posted["messages"][0]["content"].as_s.should eq("hello")
    # A unary body carries no `stream` key, as the wire sends it.
    posted.as_h.has_key?("stream").should be_false
    server.headers.first["api-key"].should eq("azure-key")
    response.choice.first.text.not_nil!.text.should eq("azure answer")
    response.provider.should eq("azure.openai")
    response.raw_response["choices"].as_a.first["finish_reason"].as_s.should eq("stop")
    http.close
  end

  it "keeps the deployment the handle names when a request overrides the model" do
    server, http, client = azure_wire_server(azure_wire_chat_path(Crig::Providers::Azure::GPT_4O)) do |_request|
      {
        content_type: "application/json",
        body:         %({"choices":[{"index":0,"message":{"role":"assistant","content":"ok"}}]}),
        status_code:  nil,
      }
    end

    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [Crig::Completion::Message.user("hi")],
      model: Crig::Providers::Azure::GPT_4,
    )
    client.completion_model(Crig::Providers::Azure::GPT_4O).completion(request)

    server.requests.first["model"].as_s.should eq(Crig::Providers::Azure::GPT_4)
    http.close
  end

  it "sends an Entra token as a bearer credential" do
    server, http, client = azure_wire_server(azure_wire_chat_path(Crig::Providers::Azure::GPT_4O)) do |_request|
      {
        content_type: "application/json",
        body:         %({"choices":[{"index":0,"message":{"role":"assistant","content":"ok"}}]}),
        status_code:  nil,
      }
    end

    token_client = Crig::Providers::Azure::Client.new(
      Crig::Providers::Azure::AzureOpenAIAuth.token("azure-token"),
      client.endpoint,
    )
    token_client.completion_model(Crig::Providers::Azure::GPT_4O).completion(azure_wire_prompt)

    server.headers.first["Authorization"].should eq("Bearer azure-token")
    http.close
  end

  it "streams text with the terminal record the reply built" do
    server, http, client = azure_wire_server(azure_wire_chat_path(Crig::Providers::Azure::GPT_4O)) do |_request|
      {
        content_type: "text/event-stream",
        body:         <<-SSE,
data: {"id":"chatcmpl-azure-stream","object":"chat.completion.chunk","model":"gpt-4o","choices":[{"index":0,"delta":{"content":"hello "}}]}

data: {"id":"chatcmpl-azure-stream","object":"chat.completion.chunk","model":"gpt-4o","choices":[{"index":0,"delta":{"content":"world"},"finish_reason":"stop"}],"usage":{"prompt_tokens":2,"completion_tokens":2,"total_tokens":4}}

data: [DONE]


SSE
        status_code: nil,
      }
    end

    response = client.completion_model(Crig::Providers::Azure::GPT_4O).stream(azure_wire_prompt)
    items = [] of Crig::StreamedAssistantContent(Crig::Client::FinalCompletionResponse)
    response.each_item { |item| items << item }

    items.select(&.kind.text?).map(&.text.not_nil!.text).should eq(["hello ", "world"])
    response.stream_final.try(&.response_id).should eq("chatcmpl-azure-stream")

    final = response.stream_final.not_nil!
    final.raw["choices"][0]["finish_reason"].as_s.should eq("stop")
    final.usage.input_tokens.should eq(2)
    final.response_id.should eq("chatcmpl-azure-stream")

    posted = server.requests.first
    posted["stream"].as_bool.should be_true
    posted["stream_options"]["include_usage"].as_bool.should be_true
    http.close
  end
end
