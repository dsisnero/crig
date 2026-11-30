require "../../spec_helper"

private def moonshot_wire_body(model : String, request : Crig::Completion::Request::CompletionRequest) : JSON::Any
  wire = Crig::Providers::Moonshot.new("key").config.chat(model)
  prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
  JSON.parse(String.new(wire.encode(prepared, Crig::Wire::Mode::Unary).body.bytes || raise "body"))
end

private def moonshot_native_reasoning(text : String)
  Crig::Completion::AssistantContent.reasoning(text).with_native(JSON.parse(%({"reasoning_content":#{text.to_json}})))
end

private def moonshot_native_turn(model : String, parts : Array(Crig::Completion::AssistantContent))
  Crig::Completion::Message.assistant(Crig::Completion::AssistantMessage.new(parts, Crig::Completion::Origin.new("openai.chat", "moonshot", model), Crig::Completion::StopReason.stop))
end

describe Crig::Providers::Moonshot do
  it "preserves assistant reasoning alongside a replayed tool call" do
    model = "kimi-k2-thinking"
    assistant = moonshot_native_turn(model, [moonshot_native_reasoning("tool planning"), Crig::Completion::AssistantContent.tool_call("call_1", "lookup", JSON.parse(%({})))])
    tool = Crig::Completion::ToolDefinition.new("lookup", "lookup", JSON.parse(%({"type":"object","properties":{}})))
    request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("Continue.").message(assistant).tools([tool]).build
    moonshot_wire_body(model, request)["messages"][0]["reasoning_content"].as_s.should eq("tool planning")
  end

  it "joins replayed reasoning blocks with newlines" do
    model = "kimi-k2.5"
    assistant = moonshot_native_turn(model, [moonshot_native_reasoning("first thought"), moonshot_native_reasoning("second thought"), Crig::Completion::AssistantContent.text("done")])
    request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("Continue.").message(assistant).build
    moonshot_wire_body(model, request)["messages"][0]["reasoning_content"].as_s.should eq("first thought\nsecond thought")
  end
end
