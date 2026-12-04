require "../../../../support/cohere_native"

private alias CM = Crig::Completion
private alias CH = CM::History
private alias MN = CohereNative

describe "Cohere native history and media originals" do
  it "the_native_target_states_what_it_carries" do
    target = MN.wire.native_api.replay_target
    target.api.as_str.should eq("cohere.chat")
    target.provider.should eq("cohere")
    target.model.should eq(MN::MODEL)
    target.accepts(MN::MODEL).user_images?.should be_false
    target.accepts("command-a-vision-07-2025").user_images?.should be_true
    target.takes_documents?.should be_true
    target.call_id_slot.should eq("/id")
    url = CM::Image.url("https://rig.rs/a.png")
    untyped = CM::Image.base64("aGk=")
    target.encodes(MN::MODEL, CH::Media.new(url, CH::Place::User)).should be_true
    target.encodes(MN::MODEL, CH::Media.new(untyped, CH::Place::User)).should be_false
    target.encodes(MN::MODEL, CH::Media.new(url, CH::Place::ToolResult)).should be_false
    target.identity(JSON.parse(%({"type":"thinking"}))).should be_empty
    target.identity(JSON.parse(%({"type":"tool_plan"}))).should eq({"type" => JSON::Any.new("tool_plan")})
    target.sends_alone?(CM::AssistantContent.text("")).should be_false
    target.sends_alone?(CM::AssistantContent.text("hi")).should be_true
    target.sends_alone?(CM::AssistantContent.reasoning("think")).should be_true
    target.sends_alone?(CM::AssistantContent.reasoning("plan").with_native(JSON.parse(%({"type":"tool_plan","tool_plan":"plan"})))).should be_false
  end

  it "user_content_and_results_are_cohere_messages" do
    call = CM::ToolCall.from_wire("call_1", CM::ToolFunction.new("lookup", JSON.parse(%({"q":"rig"}))))
    history = [CM::Message.system("be brief"), CM::Message.user([CM::UserContent.text("look"), CM::UserContent.image_base64("aGk=", CM::ImageMediaType::PNG), CM::UserContent.image_url("https://rig.rs/a.png"), CM::UserContent.document_text("notes", CM::DocumentMediaType::TXT)]),
               CM::Message.from(call), CM::Message.user([CM::UserContent.new(CM::UserContent::Kind::ToolResult, tool_result: call.result([CM::ToolResultContent.text("found"), CM::ToolResultContent.json(JSON.parse(%({"n":1})))])), CM::UserContent.text("thanks")]), CM::Message.user("next")]
    wire = MN::W::NativeChat.new(MN::W::CohereConfig.new("key"), "command-a-vision-07-2025")
    request = CM::Request::CompletionRequest.new(chat_history: history, tools: [MN.tool])
    prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
    body = JSON.parse(String.new(wire.encode(prepared, Crig::Wire::Mode::Unary).body.bytes || raise "body"))
    body["messages"].should eq(JSON.parse(%([{"role":"system","content":"be brief"},{"role":"user","content":[{"type":"text","text":"look"},{"type":"image_url","image_url":{"url":"data:image/png;base64,aGk="}},{"type":"image_url","image_url":{"url":"https://rig.rs/a.png"}},{"type":"text","text":"notes"}]},{"role":"assistant","tool_calls":[{"id":"call_1","type":"function","function":{"name":"lookup","arguments":"{\\"q\\":\\"rig\\"}"}}]},{"role":"tool","tool_call_id":"call_1","content":[{"type":"text","text":"found\\n{\\"n\\":1}"}]},{"role":"user","content":[{"type":"text","text":"thanks"},{"type":"text","text":"next"}]}])))
  end

  it "unsendable_parts_are_errors" do
    body = MN::W::Wire::NativeBody.new(MN.wire.native_api)
    [CM::UserContent.image_raw(Bytes[1]), CM::UserContent.image_base64("aGk="), CM::UserContent.document_text("%PDF", CM::DocumentMediaType::PDF), CM::UserContent.audio_url("https://rig.rs/audio"), CM::UserContent.video_url("https://rig.rs/video")].each do |part|
      expect_raises(Crig::EncodeError, /Cohere chat cannot carry/) { body.user_part(part) }
    end
  end

  it "images_are_downgraded_for_what_each_model_reads" do
    image = CM::Image.base64("iVBORw0KGgo=", CM::ImageMediaType::PNG)
    call = CM::ToolCall.from_wire("call_1", CM::ToolFunction.new("shot", JSON.parse("{}")))
    history = [CM::Message.user([CM::UserContent.text("look"), CM::UserContent.new(CM::UserContent::Kind::Image, image: image)]),
               CM::Message.assistant(CM::AssistantMessage.new([CM::AssistantContent.new(CM::AssistantContent::Kind::Image, image: image), CM::AssistantContent.new(CM::AssistantContent::Kind::ToolCall, tool_call: call)], CM::Origin.new("gemini.generate_content", "gemini", "gemini-3"), CM::StopReason.tool_use)),
               CM::Message.from(call.result([CM::ToolResultContent.new(CM::ToolResultContent::Kind::Image, image: image)])), CM::Message.user("next")]
    tool = CM::ToolDefinition.new("shot", "takes a screenshot", JSON.parse(%({"type":"object"})))
    [MN::MODEL, "command-a-vision-07-2025"].each do |model|
      wire = MN::W::CohereConfig.new("key").completion(model)
      request = CM::Request::CompletionRequest.new(chat_history: history, tools: [tool])
      prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
      body = JSON.parse(String.new(wire.encode(prepared, Crig::Wire::Mode::Unary).body.bytes || raise "body"))
      if model.includes?("vision")
        body["messages"][0]["content"][1]["type"].as_s.should eq("image_url")
        body["messages"][2]["content"].as_s.should eq(CM::History::TOOL_IMAGE_ATTACHED)
        body["messages"][3]["content"][1]["type"].as_s.should eq("image_url")
      else
        body.to_json.should_not contain("image_url")
      end
    end
  end
end
