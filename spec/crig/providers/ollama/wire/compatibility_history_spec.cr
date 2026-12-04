require "../../../../support/ollama_native"

private alias OH = OllamaNative
private alias HC = Crig::Completion

private def ollama_compat_reply(arguments : JSON::Any)
  reply = JSON.parse({"id" => "chatcmpl-1", "object" => "chat.completion", "created" => 0, "model" => "qwen3:4b", "system_fingerprint" => "fp_ollama", "choices" => [{"index" => 0, "finish_reason" => "tool_calls", "message" => {"role" => "assistant", "content" => "", "tool_calls" => [{"id" => "call_1", "index" => 0, "type" => "function", "function" => {"name" => "add", "arguments" => arguments}}]}}]}.to_json)
  wire = OH::W::OllamaConfig.new.completion("qwen3:4b")
  response = Crig::Driver::Model.new(wire, WireSpecStreamTransport.new([Crig::HttpClient::WireFrame.text(reply.to_json)])).call(OH.request)
  response.tool_calls.first
end

describe "Ollama original Compatibility history findings" do
  it "arguments_are_always_an_object" do
    ollama_compat_reply(JSON::Any.new(%q("{\"x\":1}"))).function.arguments_value.should eq(JSON.parse(%({"x":1})))
    malformed = ollama_compat_reply(JSON::Any.new(%q({"x": 1)))
    malformed.function.arguments_value.should eq(JSON.parse(%({"x":1})))
    malformed.function.invalid_arguments.should_not be_nil
    ollama_compat_reply(JSON::Any.new("null")).function.arguments_value.should eq(JSON.parse("{}"))
    call = HC::ToolCall.from_wire("call_1", HC::ToolFunction.new("add", JSON::Any.new(nil)))
    turn = HC::AssistantMessage.new([HC::AssistantContent.new(HC::AssistantContent::Kind::ToolCall, tool_call: call)], HC::Origin.new("openai.chat", "ollama", "qwen3:4b"), HC::StopReason.tool_use)
    request = HC::Request::CompletionRequest.new(chat_history: [HC::Message.user("q"), HC::Message.assistant(turn), HC::Message.user("next")], tools: [OH.tool("add"), OH.tool("shot")])
    OH.sent(request, OH::W::OllamaConfig.new.completion("qwen3:4b"))["messages"][1]["tool_calls"][0]["function"]["arguments"].as_s.should eq("{}")
  end

  it "images_ollama_does_not_read_are_downgraded" do
    image = HC::Image.base64("iVBORw0KGgo=", HC::ImageMediaType::PNG)
    linked = HC::UserContent.image_url("https://example.com/a.png", HC::ImageMediaType::PNG)
    call = HC::ToolCall.from_wire("call_1", HC::ToolFunction.new("shot", JSON.parse("{}")))
    assistant = HC::Message.assistant(HC::AssistantMessage.new([HC::AssistantContent.new(HC::AssistantContent::Kind::Image, image: image), HC::AssistantContent.new(HC::AssistantContent::Kind::ToolCall, tool_call: call)], HC::Origin.new("gemini.generate_content", "gemini", "gemini-3"), HC::StopReason.tool_use))
    history = [HC::Message.user([HC::UserContent.text("look"), linked]), assistant, HC::Message.from(call.result([HC::ToolResultContent.new(HC::ToolResultContent::Kind::Image, image: image)])), HC::Message.user("next")]
    request = HC::Request::CompletionRequest.new(chat_history: history, tools: [OH.tool("add"), OH.tool("shot")])
    body = OH.sent(request, OH::W::OllamaConfig.new.completion("qwen3:4b"))
    body["messages"][0].to_json.should contain(HC::History::IMAGE_UNSENDABLE)
    body["messages"][2]["content"].as_s.should eq(HC::History::TOOL_IMAGE_ATTACHED)
    body["messages"][3]["content"][1]["image_url"]["url"].as_s.should eq("data:image/png;base64,iVBORw0KGgo=")
    native = OH.sent(request, OH.wire("qwen3:4b"))
    native["messages"][0]["content"].as_s.should contain(HC::History::IMAGE_UNSENDABLE)
    native["messages"][2]["content"].as_s.should eq(HC::History::TOOL_IMAGE_ATTACHED)
    native["messages"][3]["images"][0].as_s.should eq("iVBORw0KGgo=")
  end
end
