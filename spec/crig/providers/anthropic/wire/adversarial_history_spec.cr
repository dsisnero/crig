require "../../../../support/anthropic_native"

private alias AH = AnthropicNative
private alias HC = Crig::Completion

private def ah_assistant(parts, stop = HC::StopReason.stop)
  HC::Message.assistant(HC::AssistantMessage.new(parts, HC::Origin.new("openai.chat", "openai", "gpt-4.1"), stop))
end

private def ah_call
  HC::AssistantContent.tool_call("x", "lookup", JSON.parse("{}"))
end

private def ah_result
  HC::UserContent.new(HC::UserContent::Kind::ToolResult, tool_result: ah_call.tool_call.not_nil!.result([HC::ToolResultContent.text("r")]))
end

describe "Messages adversarial original histories" do
  it "adversarial_histories_encode_to_requests_anthropic_takes" do
    histories = [
      [HC::Message.user("a"), ah_assistant([HC::AssistantContent.text("one")]), HC::Message.system("mid"), ah_assistant([HC::AssistantContent.text("two")]), HC::Message.user("q")],
      [HC::Message.user("a"), ah_assistant([ah_call], HC::StopReason.tool_use), HC::Message.system("mid"), HC::Message.user([HC::UserContent.text("note"), ah_result]), HC::Message.user("q")],
      [HC::Message.user("a"), ah_assistant([ah_call], HC::StopReason.tool_use), HC::Message.user("  "), HC::Message.user([ah_result])],
      [HC::Message.system("s0"), HC::Message.user("a"), HC::Message.system("s1"), HC::Message.user("b"), HC::Message.system("s2"), ah_assistant([HC::AssistantContent.text("ok")]), HC::Message.user("end")],
      [HC::Message.user("a"), ah_assistant([ah_call], HC::StopReason.aborted("cut")), HC::Message.system("mid"), HC::Message.user([ah_result]), HC::Message.user("q")],
    ]
    %w[claude-opus-5-5 claude-sonnet-4-6].each do |model|
      histories.each do |history|
        request = HC::Request::CompletionRequest.new(chat_history: history, max_tokens: 64, tools: [AH.tool])
        messages = AH.sent(request, AH.wire(model))["messages"].as_a
        messages.each_with_index do |message, index|
          content = message["content"].as_a
          content.should_not be_empty
          content.each { |block| block["text"].as_s.strip.should_not be_empty if block["type"].as_s == "text" }
          if message["role"].as_s == "system"
            before = messages[...index].reverse.find { |item| item["role"].as_s != "system" }
            after = messages[(index + 1)..].find { |item| item["role"].as_s != "system" }
            before.not_nil!["role"].as_s.should eq("user")
            after.not_nil!["role"].as_s.should eq("assistant") if after
          elsif message["role"].as_s == "assistant"
            calls = content.select { |block| block["type"].as_s == "tool_use" }
            next if calls.empty?
            answer = messages[index + 1]
            answer["role"].as_s.should eq("user")
            leading = answer["content"].as_a.take_while { |block| block["type"].as_s == "tool_result" }.map(&.["tool_use_id"].as_s)
            calls.each { |call| leading.should contain(call["id"].as_s) }
          end
        end
      end
    end
  end
end
