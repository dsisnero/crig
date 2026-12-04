require "../../../spec_helper"

# A refusal the provider reports is visible text on the turn, and the streamed
# path surfaces it the same way the pinned Chat wire does.
describe "OpenAI chat refusal normalization" do
  it "streams refusal deltas while ignoring the opening empty refusal frame" do
    server = FakeOpenAIChatServer.new do |_request|
      {
        content_type: "text/event-stream",
        body:         <<-SSE,
data: {"id":"chatcmpl-refusal-stream","choices":[{"delta":{"content":null,"refusal":""}}]}

data: {"id":"chatcmpl-refusal-stream","choices":[{"delta":{"content":null,"refusal":"blocked"},"finish_reason":"stop"}]}

data: [DONE]


SSE
      }
    end
    http_server = server.http_server
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = Crig::Providers::OpenAI::CompletionsClient.new("test-key", "http://127.0.0.1:#{address.port}/v1")
    response = client.completion_model(Crig::Providers::OpenAI::GPT_4O).stream(
      Crig::Completion::Request::CompletionRequestBuilder.from_prompt("Refuse this").build
    )
    items = [] of Crig::Streaming::Item(Crig::Streaming::StreamEvent)
    response.each_item { |item| items << item }

    items.compact_map(&.event).select(&.event.text?).map(&.text).should eq(["blocked"])
    response.finish.response_id.should eq("chatcmpl-refusal-stream")

    http_server.close
  end
end
