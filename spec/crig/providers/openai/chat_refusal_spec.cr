require "../../../spec_helper"

private def openai_chat_refusal_response(message : String) : Crig::Providers::OpenAI::Chat::CompletionResponse
  Crig::Providers::OpenAI::Chat::CompletionResponse.from_json_value(JSON.parse(%({
    "id":"chatcmpl-refusal",
    "object":"chat.completion",
    "created":0,
    "model":"gpt-4o",
    "choices":[{"index":0,"message":#{message},"finish_reason":"stop"}]
  })))
end

describe "OpenAI chat refusal normalization" do
  it "exposes a top-level refusal when the wire content is null" do
    response = openai_chat_refusal_response(%({"role":"assistant","content":null,"refusal":"blocked"}))

    response.text_response.should eq("blocked")
    response.to_completion_response(JSON.parse(response.to_json)).choice.first.text.not_nil!.text.should eq("blocked")
  end

  it "does not duplicate a refusal beside visible assistant content" do
    response = openai_chat_refusal_response(%({"role":"assistant","content":"visible","refusal":"blocked"}))

    response.text_response.should eq("visible")
    response.to_completion_response(JSON.parse(response.to_json)).choice.first.text.not_nil!.text.should eq("visible")
    response.choices.first.message.to_core_message.content.first.as(Crig::Completion::AssistantContent).text.not_nil!.text.should eq("visible")
  end

  it "converts a refusal-only assistant message back into core history" do
    message = Crig::Providers::OpenAI::Chat::Message.from_json_value(
      JSON.parse(%({"role":"assistant","content":null,"refusal":"blocked"}))
    )

    message.to_core_message.content.first.as(Crig::Completion::AssistantContent).text.not_nil!.text.should eq("blocked")
  end

  it "uses the fallback for empty content without losing tool calls" do
    response = openai_chat_refusal_response(%({
      "role":"assistant",
      "content":"",
      "refusal":"blocked",
      "tool_calls":[{"id":"call_1","type":"function","function":{"name":"lookup","arguments":"{}"}}]
    }))

    choice = response.to_completion_response(JSON.parse(response.to_json)).choice.to_a
    choice.size.should eq(2)
    choice.first.text.not_nil!.text.should eq("blocked")
    choice.last.tool_call.not_nil!.function.name.should eq("lookup")
  end

  it "keeps a refusal content part over the sibling fallback and rejects an empty refusal-only response" do
    part_refusal = openai_chat_refusal_response(%({
      "role":"assistant",
      "content":[{"type":"refusal","refusal":"part refusal"}],
      "refusal":"sibling refusal"
    }))
    part_refusal.to_completion_response(JSON.parse(part_refusal.to_json)).choice.first.text.not_nil!.text.should eq("part refusal")

    empty = openai_chat_refusal_response(%({"role":"assistant","content":null,"refusal":""}))
    empty.text_response.should be_nil
    expect_raises(Crig::ProviderError, /empty/) do
      empty.to_completion_response(JSON.parse(empty.to_json))
    end
  end

  it "joins every non-empty assistant part, refusals included" do
    response = openai_chat_refusal_response(%({
      "role":"assistant",
      "content":[
        {"type":"text","text":"first"},
        {"type":"refusal","refusal":"second"},
        {"type":"text","text":"third"}
      ]
    }))

    response.text_response.should eq("first\nsecond\nthird")
  end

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
    items = [] of Crig::StreamedAssistantContent(Crig::Client::FinalCompletionResponse)
    response.each_item { |item| items << item }

    items.select(&.kind.text?).map(&.text.not_nil!.text).should eq(["blocked"])
    response.stream_final.try(&.response_id).should eq("chatcmpl-refusal-stream")

    http_server.close
  end
end
