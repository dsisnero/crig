require "../../../spec_helper"

module Crig::Providers::Anthropic
  describe "streaming request construction" do
    it "moves invalid Claude 4.8 mid-conversation system positions after the next user turn" do
      request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("Now review this other file.")
        .message(Crig::Completion::Message.user("Review this code."))
        .message(Crig::Completion::Message.system("Require explicit type annotations."))
        .max_tokens(64_i64)
        .build

      payload = AnthropicCompletionRequest.from_params(
        AnthropicRequestParams.new("claude-opus-4-8", request),
      ).to_json_value

      payload["system"]?.should be_nil
      payload["messages"].as_a.map { |message| message["role"].as_s }.should eq(["user", "user", "system"])
      payload["messages"].as_a[2]["content"].as_s.should eq("Require explicit type annotations.")
    end

    it "keeps Claude 4.8 system messages immediately before assistant turns" do
      request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("Ignored")
        .message(Crig::Completion::Message.user("Review this code."))
        .message(Crig::Completion::Message.system("Require explicit type annotations."))
        .message(Crig::Completion::Message.assistant("I will enforce explicit type annotations."))
        .max_tokens(64_i64)
        .build

      payload = AnthropicCompletionRequest.from_params(AnthropicRequestParams.new("claude-opus-4-8", request)).to_json_value

      payload["system"]?.should be_nil
      payload["messages"].as_a.map { |message| message["role"].as_s }.should eq(["user", "system", "assistant", "user"])
    end

    it "keeps Claude 4.8 system messages after assistant server tool replay" do
      raw_tool = JSON.parse(%({"anthropic_content":{"type":"server_tool_use","id":"srvtoolu_01","name":"web_search","input":{"query":"clear daytime sky color"}}}))
      assistant_content = [Crig::Completion::AssistantContent.text("", raw_tool)] of Crig::Completion::UserContent | Crig::Completion::AssistantContent
      assistant = Crig::Completion::Message.new(
        Crig::Completion::Message::Role::Assistant,
        assistant_content,
      )
      request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("Ignored")
        .message(assistant)
        .message(Crig::Completion::Message.system("Answer in Spanish."))
        .message(Crig::Completion::Message.assistant("Entendido."))
        .max_tokens(64_i64)
        .build

      payload = AnthropicCompletionRequest.from_params(AnthropicRequestParams.new("claude-opus-4-8", request)).to_json_value

      payload["system"]?.should be_nil
      messages = payload["messages"].as_a
      messages[0]["content"].as_a.first["type"].as_s.should eq("server_tool_use")
      messages[1]["role"].as_s.should eq("system")
    end

    it "drops tool choice when no tools are advertised" do
      requests = [] of JSON::Any
      http_server = HTTP::Server.new do |context|
        requests << JSON.parse(context.request.body.not_nil!.gets_to_end)
        context.response.content_type = "text/event-stream"
        context.response.print <<-SSE
data: {"type":"message_start","message":{"id":"msg_stream_1","role":"assistant","content":[],"model":"claude-opus-4-6","stop_reason":null,"stop_sequence":null,"usage":{"input_tokens":1,"output_tokens":0}}}

data: {"type":"message_delta","delta":{"stop_reason":"end_turn","stop_sequence":null},"usage":{"output_tokens":1}}

data: {"type":"message_stop"}

SSE
      end

      begin
        address = http_server.bind_tcp("127.0.0.1", 0)
      rescue ex : Socket::BindError
        ex.to_s.should contain("Operation not permitted")
        http_server.close
        next
      end
      spawn { http_server.listen }

      request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("Hi")
        .max_tokens(64_i64)
        .tool_choice(Crig::Completion::ToolChoice.auto)
        .build
      client = Client.new("test-key", "http://127.0.0.1:#{address.port}")
      client.completion_model(CLAUDE_OPUS_4_6).stream(request).each_item { |_| }

      requests.size.should eq(1)
      requests.first.as_h.has_key?("tool_choice").should be_false
      requests.first.as_h.has_key?("tools").should be_false

      http_server.close
    end

    it "keeps documents after leading system messages" do
      request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("Prompt")
        .message(Crig::Completion::Message.system("System prompt"))
        .message(Crig::Completion::Message.assistant("Earlier assistant turn"))
        .message(Crig::Completion::Message.system("Mid-conversation instruction"))
        .document(Crig::Completion::Request::Document.new("doc1", "Document text."))
        .max_tokens(64_i64)
        .build

      payload = AnthropicCompletionRequest.from_params(
        AnthropicRequestParams.new(CLAUDE_OPUS_4_6, request),
      ).to_json_value

      payload["system"].as_a.map { |entry| entry["text"].as_s }.should eq(["System prompt", "Mid-conversation instruction"])
      messages = payload["messages"].as_a
      messages.size.should eq(3)
      messages[0]["role"].as_s.should eq("user")
      messages[0].to_json.should contain("<file id: doc1>")
      messages[1]["role"].as_s.should eq("assistant")
      messages[2]["role"].as_s.should eq("user")
    end
  end
end
