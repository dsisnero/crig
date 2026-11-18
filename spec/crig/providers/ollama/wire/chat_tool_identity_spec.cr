require "../../../../spec_helper"

# Ported from `providers/ollama/tests.rs`
# (`daemon_issued_call_ids_replay_and_minted_handles_do_not`, upstream #2538):
# Ollama correlates a tool result by `tool_name`, and carries a call id only
# when the daemon itself issued one. A handle rig minted never travels.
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
  encoded = Crig::Providers::Ollama::OllamaConfig.new.completion("qwen3:4b")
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

    it "never sends a handle rig minted" do
      minted = Crig::Completion::ToolCall.new("", ollama_tool_function)
      messages = ollama_tool_messages([ollama_tool_asset(minted), ollama_tool_result(minted)])

      messages[0]["tool_calls"].as_a[0].as_h.has_key?("id").should be_false
      messages[1].as_h.has_key?("tool_call_id").should be_false
      messages[1]["tool_name"].as_s.should eq("add")
    end
  end
end
