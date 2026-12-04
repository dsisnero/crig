require "../../../../spec_helper"

private alias MiRC = Crig::Completion
private alias MiRW = Crig::Providers::OpenAI::Wire

private MISTRAL_REPLAY_MODEL = "mistral-large-latest"

private def mistral_replay_wire(model : String = MISTRAL_REPLAY_MODEL) : MiRW::Chat::ChatWire
  Crig::Providers::OpenAI::OpenAIConfig.with_key(MiRW::Dialects::MISTRAL, "mistral-key").chat(model)
end

private def mistral_replay_turn(content : Array(MiRC::AssistantContent), model : String = MISTRAL_REPLAY_MODEL) : MiRC::Message
  MiRC::Message.assistant(MiRC::AssistantMessage.new(content, MiRC::Origin.new("openai.chat", "mistral", model), MiRC::StopReason.stop))
end

private def mistral_replay_body(
  history : Array(MiRC::Message),
  wire = mistral_replay_wire,
  tools = [] of MiRC::ToolDefinition,
  tool_choice : MiRC::ToolChoice? = nil,
  additional_params : JSON::Any? = nil,
) : JSON::Any
  request = MiRC::Request::CompletionRequest.new(
    chat_history: history,
    tools: tools,
    tool_choice: tool_choice,
    additional_params: additional_params,
  )
  prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
  JSON.parse(String.new(wire.encode(prepared, Crig::Wire::Mode::Unary).body.bytes || raise "body"))
end

private def mistral_replay_tools : Array(MiRC::ToolDefinition)
  [MiRC::ToolDefinition.new("lookup", "look up", JSON.parse(%({"type":"object","properties":{}})))]
end

describe "Mistral Chat target-aware replay" do
  it "attaches its replay policy to the configured Chat wire" do
    wire = mistral_replay_wire
    target = wire.describe.replay || raise "missing replay target"
    target.api.as_str.should eq("openai.chat")
    target.provider.should eq("mistral")
    target.model.should eq(MISTRAL_REPLAY_MODEL)
    # The dialect's later-system policy is the quirk's (pi's default fold).
    target.later_system(MISTRAL_REPLAY_MODEL).leading?.should be_true
  end

  it "folds a later system message into the leading one" do
    body = mistral_replay_body([
      MiRC::Message.system("first"),
      MiRC::Message.user("q"),
      MiRC::Message.system("second"),
      MiRC::Message.user("r"),
    ])
    messages = body["messages"].as_a
    messages[0]["role"].should eq(JSON::Any.new("system"))
    messages[0]["content"].to_json.should contain("first\\n\\nsecond")
    # The remaining user turns fold into one.
    messages.count { |message| message["role"].as_s == "user" }.should eq(1)
    messages.last["content"].to_json.should contain("q")
    messages.last["content"].to_json.should contain("r")
  end

  it "relaxes a forced tool choice beside a structured format" do
    body = mistral_replay_body(
      [MiRC::Message.user("q")],
      tools: mistral_replay_tools,
      tool_choice: MiRC::ToolChoice.required,
      additional_params: JSON.parse(%({"response_format":{"type":"json_schema"}})),
    )
    body["tool_choice"].should eq(JSON::Any.new("auto"))
    body["response_format"]["type"].as_s.should eq("json_schema")
  end

  it "replays its own thinking item as a content part and a foreign turn canonically" do
    thinking = MiRC::AssistantContent.reasoning("weighing").with_native(JSON.parse(%({"type":"thinking","thinking":[{"type":"text","text":"weighing"}]})))
    own = mistral_replay_body([MiRC::Message.user("q"), mistral_replay_turn([thinking, MiRC::AssistantContent.text("answer")])])
    own["messages"][1]["content"].as_a[0]["type"].as_s.should eq("thinking")

    foreign = mistral_replay_body([MiRC::Message.user("q"), MiRC::Message.assistant(MiRC::AssistantMessage.new([thinking, MiRC::AssistantContent.text("answer")], MiRC::Origin.new("openai.chat", "other", MISTRAL_REPLAY_MODEL), MiRC::StopReason.stop))])
    foreign["messages"][1]["content"].should eq(JSON::Any.new("weighinganswer"))
  end

  it "keeps unknown native parts and does not add legacy assistant fields" do
    item = JSON.parse(%({"type":"future_part","payload":{"signed":"kept"}}))
    block = MiRC::AssistantContent.opaque(MiRC::Opaque.new(item, replay: true))
    body = mistral_replay_body([MiRC::Message.user("q"), mistral_replay_turn([block])])
    body["messages"][1].should eq(JSON.parse(%({"role":"assistant","content":[{"type":"future_part","payload":{"signed":"kept"}}]})))
  end

  it "keeps the pinned required tool choice without a structured format" do
    body = mistral_replay_body([MiRC::Message.user("q")], tools: mistral_replay_tools, tool_choice: MiRC::ToolChoice.required)
    body["tool_choice"].should eq(JSON::Any.new("required"))
  end

  it "rebuilds only the pinned media chunks and preserves all other parts" do
    body = JSON.parse(%({"messages":[{"role":"assistant","content":[
      {"type":"text","text":"answer","extra":"kept"},
      {"type":"image_url","image_url":{"url":"https://example.invalid/a.png"},"extra":"removed"},
      {"type":"input_audio","input_audio":{"data":"AAAA","format":"wav"}},
      {"type":"file","file":{"file_data":"data:application/pdf;base64,AAAA"}},
      {"type":"file","file":{"file_id":"file-1"}}
    ]}]}))
    MiRW::Chat::MistralBody.finalize(body).should eq(JSON.parse(%({"messages":[{"role":"assistant","content":[
      {"type":"text","text":"answer","extra":"kept"},
      {"type":"image_url","image_url":{"url":"https://example.invalid/a.png"}},
      {"type":"input_audio","input_audio":"AAAA"},
      {"type":"document_url","document_url":"data:application/pdf;base64,AAAA","document_name":null},
      {"type":"file","file_id":"file-1"}
    ]}]})))
  end

  it "keeps a whole foreign call id and refuses video" do
    long = "toolu_01ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghij"
    call = MiRC::ToolCall.from_wire(long, MiRC::ToolFunction.new("lookup", JSON.parse(%({"q":1}))))
    block = MiRC::AssistantContent.new(MiRC::AssistantContent::Kind::ToolCall, tool_call: call)
    result = MiRC::UserContent.new(MiRC::UserContent::Kind::ToolResult, tool_result: call.result([MiRC::ToolResultContent.text("found")]))
    body = mistral_replay_body([
      MiRC::Message.user("q"),
      mistral_replay_turn([block]),
      MiRC::Message.user([result]),
    ], tools: mistral_replay_tools)
    body["messages"][1]["tool_calls"][0]["id"].should eq(JSON::Any.new(long))
    body["messages"][2]["tool_call_id"].should eq(JSON::Any.new(long))

    video = mistral_replay_body([MiRC::Message.user([MiRC::UserContent.video_url("https://example.invalid/video.mp4")])])
    video.to_json.should contain(MiRC::History::VIDEO_UNSENDABLE)
    video.to_json.should_not contain("video_url")
  end

  it "reads images on its vision models only" do
    pixtral = mistral_replay_body([MiRC::Message.user([MiRC::UserContent.image_url("https://example.invalid/image.png")])], mistral_replay_wire("pixtral-large-latest"))
    pixtral.to_json.should contain("image_url")
    codestral = mistral_replay_body([MiRC::Message.user([MiRC::UserContent.image_url("https://example.invalid/image.png")])], mistral_replay_wire("codestral-latest"))
    codestral.to_json.should contain(MiRC::History::USER_IMAGE_OMITTED)
    codestral.to_json.should_not contain("image_url")
  end

  it "uses prepared replay through the actual unary and streamed drivers" do
    [false, true].each do |streaming|
      wire = mistral_replay_wire
      frame = %({"id":"reply","object":"chat.completion","model":"reported","choices":[{"index":0,"message":{"role":"assistant","content":"answer"},"finish_reason":"stop"}]})
      transport = WireSpecStreamTransport.new(stream_frames(frame))
      model = Crig::Driver::Model.new(wire, transport)
      item = JSON.parse(%({"type":"thinking","thinking":[{"type":"text","text":"plan"}]}))
      turn = mistral_replay_turn([MiRC::AssistantContent.reasoning("plan").with_native(item)], "mistral-small-latest")
      request = MiRC::Request::CompletionRequest.new(chat_history: [MiRC::Message.user("q"), turn], model: "mistral-small-latest")
      response = streaming ? model.stream(request).finish : model.call(request)
      body = JSON.parse(String.new(transport.payloads.first.body.bytes || raise "body"))
      body["model"].as_s.should eq("mistral-small-latest")
      body["messages"][1].should eq(JSON.parse(%({"role":"assistant","content":[{"type":"thinking","thinking":[{"type":"text","text":"plan"}]}]})))
      response.origin.api.as_str.should eq("openai.chat")
      response.origin.provider.should eq("mistral")
      response.origin.model.should eq("mistral-small-latest")
      response.origin.response_model.should eq("reported")
    end
  end
end
