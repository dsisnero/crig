require "../../../../spec_helper"

# Pinned chat.rs::call_item and tool_message spell the same identity on calls
# and results, including local identities. The tool name remains independent.
private def ollama_tool_function : Crig::Completion::ToolFunction
  Crig::Completion::ToolFunction.new("add", JSON.parse(%({"x":1})))
end

private def ollama_tool_asset(call : Crig::Completion::ToolCall) : Crig::Completion::Message
  Crig::Completion::Message.new(
    Crig::Completion::Message::Role::Assistant,
    [
      Crig::Completion::AssistantContent.new(
        Crig::Completion::AssistantContent::Kind::ToolCall,
        nil,
        call,
      ).as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
    ],
  )
end

private def ollama_tool_result(call : Crig::Completion::ToolCall) : Crig::Completion::Message
  Crig::Completion::Message.new(
    Crig::Completion::Message::Role::User,
    [
      Crig::Completion::UserContent.new(
        Crig::Completion::UserContent::Kind::ToolResult,
        tool_result: call.result([Crig::Completion::ToolResultContent.text("2")]),
      ).as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
    ],
  )
end

private def ollama_tool_messages(history : Array(Crig::Completion::Message)) : Array(JSON::Any)
  request = Crig::Completion::Request::CompletionRequest.new(chat_history: history)
  encoded = Crig::Providers::Ollama::OllamaConfig.new.native_completion("qwen3:4b")
    .encode(request, Crig::Wire::Mode::Unary)
  JSON.parse(String.new(encoded.body.bytes.not_nil!))["messages"].as_a
end

describe Crig::Providers::Ollama::Wire::Chat do
  describe "tool-call identity on replay (upstream #2538)" do
    it "replays a daemon-issued call id on the call and on its result" do
      issued = Crig::Completion::ToolCall.from_dual_wire("", "call_daemon_1", ollama_tool_function)
      messages = ollama_tool_messages([ollama_tool_asset(issued), ollama_tool_result(issued)])

      messages[0]["tool_calls"].as_a[0]["id"].as_s.should eq("call_daemon_1")
      messages[1]["tool_call_id"].as_s.should eq("call_daemon_1")
      # The daemon correlates by the tool's name, which is never the call id.
      messages[1]["tool_name"].as_s.should eq("add")
    end

    it "spells a local identity consistently on the call and result" do
      minted = Crig::Completion::ToolCall.new("", ollama_tool_function)
      messages = ollama_tool_messages([ollama_tool_asset(minted), ollama_tool_result(minted)])

      messages[0]["tool_calls"][0]["id"].should eq(messages[1]["tool_call_id"])
      messages[1]["tool_call_id"].as_s.should_not be_empty
      messages[1]["tool_name"].as_s.should eq("add")
    end
  end
end
