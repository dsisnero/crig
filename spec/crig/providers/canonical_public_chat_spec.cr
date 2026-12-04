require "../../spec_helper"

private alias CPC = Crig::Completion

private def canonical_public_chat_model(provider : String, base_url : String)
  case provider
  when "deepseek"
    Crig::Providers::DeepSeek::Client.new("test-key", base_url).completion_model("deepseek-reasoner")
  when "openrouter"
    Crig::Providers::OpenRouter::Client.new("test-key", base_url).completion_model("openai/gpt-4o")
  else
    Crig::Providers::Mistral::Client.new("test-key", base_url).completion_model("mistral-large-latest")
  end
end

describe "canonical public Chat consumers" do
  %w[deepseek openrouter mistral].each do |provider|
    it "round trips #{provider} unary and SSE tool calls through stored tagged history" do
      server = FakeOpenAIChatServer.new do |request|
        answered = request["messages"].as_a.any? { |message| message["role"].as_s == "tool" }
        text = answered ? "Done" : "Adding"
        finish = answered ? "stop" : "tool_calls"
        call = JSON.parse(%({"id":"call_1","type":"function","function":{"name":"add","arguments":"{}"}}))
        if request["stream"]?.try(&.as_bool?) == true
          delta = {"content" => JSON::Any.new(text)}
          unless answered
            call.as_h["index"] = JSON::Any.new(0_i64)
            delta["tool_calls"] = JSON::Any.new([call])
          end
          chunk = ChatNativeHistory.chunk(JSON::Any.new(delta), finish)
          {content_type: "text/event-stream", body: "data: #{chunk}\n\ndata: [DONE]\n\n"}
        else
          message = {"role" => JSON::Any.new("assistant"), "content" => JSON::Any.new(text)}
          message["tool_calls"] = JSON::Any.new([call]) unless answered
          {content_type: "application/json", body: ChatNativeHistory.whole(JSON::Any.new(message), finish)}
        end
      end
      http = server.http_server
      address = http.bind_tcp("127.0.0.1", 0)
      spawn { http.listen }
      begin
        model = canonical_public_chat_model(provider, "http://127.0.0.1:#{address.port}")
        tool = CPC::ToolDefinition.new("add", "add", JSON.parse(%({"type":"object","properties":{}})))
        [false, true].each do |streamed|
          request = CPC::Request::CompletionRequest.new(chat_history: [CPC::Message.user("add")], tools: [tool])
          response = streamed ? model.stream(request).finish : model.completion(request)
          response.text.should eq("Adding")
          response.origin.provider.should eq(provider)
          call = response.tool_calls.first
          call.id.should eq(CPC::CallId.from_wire("call_1"))
          stored = CPC::Message.from_json(response.message.not_nil!.to_json)
          stored.content.compact_map { |part| part.as(CPC::AssistantContent).tool_call }.first.id.should eq(call.id)
          result = CPC::Message.user([CPC::UserContent.new(CPC::UserContent::Kind::ToolResult, tool_result: call.result([CPC::ToolResultContent.text("3")]))])
          next_request = CPC::Request::CompletionRequest.new(chat_history: [CPC::Message.user("add"), stored, result, CPC::Message.user("next")], tools: [tool])
          next_response = streamed ? model.stream(next_request).finish : model.completion(next_request)
          next_response.text.should eq("Done")
          messages = server.requests.last["messages"].as_a
          assistant = messages.find { |message| message["role"] == "assistant" }.not_nil!
          assistant["tool_calls"][0]["id"].should eq("call_1")
          assistant["tool_calls"][0]["function"]["name"].should eq("add")
          feedback = messages.find { |message| message["role"] == "tool" }.not_nil!
          feedback["tool_call_id"].should eq("call_1")
          feedback["content"].should eq("3")
        end
        server.requests.size.should eq(4)
        server.headers.each { |headers| headers["Authorization"].should eq("Bearer test-key") }
      ensure
        http.close
      end
    end
  end
end
