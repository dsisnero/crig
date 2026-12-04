require "../../spec_helper"

describe "v0.42 completion message compatibility" do
  it "requires a tag when reading assistant text and round-trips the tagged shape" do
    tagged = %({"type":"text","text":"current text"})

    content = Crig::Completion::AssistantContent.from_json(tagged)
    content.kind.text?.should be_true
    content.text.not_nil!.text.should eq("current text")
    content.to_json.should eq(tagged)

    expect_raises(Crig::Completion::MessageError) do
      Crig::Completion::AssistantContent.from_json(%({"text":"legacy text"}))
    end
  end

  it "round-trips every current tagged assistant content variant" do
    tool_call = Crig::Completion::AssistantContent.tool_call(
      "call_abc",
      "get_weather",
      JSON.parse(%({"city":"Denver"})),
    )
    reasoning = Crig::Completion::AssistantContent.new(
      Crig::Completion::AssistantContent::Kind::Reasoning,
      reasoning: Crig::Completion::Reasoning.new("check forecast"),
    )
    image = Crig::Completion::AssistantContent.image_base64("YWJj", Crig::Completion::ImageMediaType::PNG)

    # The variant names are serde's lowercase ones, so a tool call is
    # `toolcall`: v0.43 renamed the tag v0.42 wrote as `tool_call`.
    tool_call.to_json.should eq(%({"type":"toolcall","id":{"provider":"call_abc"},"function":{"name":"get_weather","arguments":{"city":"Denver"}}}))
    # Reasoning stores its text and redaction only; a signature or ciphertext
    # is provider data and lives in its provider item.
    reasoning.to_json.should eq(%({"type":"reasoning","text":"check forecast"}))
    # A media type stores as serde's lowercase name, not the variant's.
    image.to_json.should eq(%({"type":"image","data":{"type":"base64","value":"YWJj"},"media_type":"png"}))

    Crig::Completion::AssistantContent.from_json(tool_call.to_json).tool_call.not_nil!.function.name.should eq("get_weather")
    Crig::Completion::AssistantContent.from_json(reasoning.to_json).reasoning.not_nil!.text.should eq("check forecast")
    Crig::Completion::AssistantContent.from_json(image.to_json).image.not_nil!.media_type.should eq(Crig::Completion::ImageMediaType::PNG)
  end

  it "keeps provider extras in the provider item, never in a portable field" do
    item = JSON.parse(%({"type":"text","text":"cited","citations":["citation-1"]}))
    assistant = Crig::Completion::AssistantContent.text("cited").with_native(item)

    stored = JSON.parse(assistant.to_json)
    stored["type"].should eq(JSON.parse(%("text")))
    stored["text"].should eq(JSON.parse(%("cited")))
    stored["native"]["item"].should eq(item)
    assistant.native_item.not_nil!.should eq(item)
    Crig::Completion::AssistantContent.from_json(assistant.to_json).native_item.not_nil!.should eq(item)

    # A portable part states no provider extras, and unknown keys are dropped.
    Crig::Completion::AssistantContent.text("plain").to_json.should eq(%({"type":"text","text":"plain"}))
    Crig::Completion::AssistantContent.from_json(%({"type":"text","text":"future","future_field":1})).to_json.should eq(%({"type":"text","text":"future"}))
    JSON.parse(Crig::Completion::AssistantContent.new(Crig::Completion::AssistantContent::Kind::Image, image: Crig::Completion::Image.url("https://example.test/image.png")).to_json).should eq(JSON.parse(%({"type":"image","data":{"type":"url","value":"https://example.test/image.png"}})))
  end

  it "keeps one tagged call identity and its provider item in their own slots" do
    function = Crig::Completion::ToolFunction.new("get_weather", JSON.parse(%({"city":"Denver"})))
    call = Crig::Completion::ToolCall.from_wire("call_abc", function)

    call.id.wire.should eq("call_abc")
    call.id.provider.not_nil!.as_str.should eq("call_abc")
    call.to_json.should eq(%({"id":{"provider":"call_abc"},"function":{"name":"get_weather","arguments":{"city":"Denver"}}}))

    round_trip = Crig::Completion::ToolCall.from_json(call.to_json)
    round_trip.id.provider.not_nil!.as_str.should eq("call_abc")

    # The pre-v0.43 `call_id` key names nothing recoverable under the tagged
    # identity, so a document carrying it no longer loads (upstream
    # `legacy_call_id_key_cannot_recover_an_untagged_identity`).
    expect_raises(Crig::Completion::MessageError) do
      Crig::Completion::ToolCall.from_json(%({"id":"minted","call_id":"call_legacy","function":{"name":"get_weather","arguments":{}}}))
    end

    Crig::Completion::ToolCall.from_wire("", function).id.wire.should_not be_empty
    Crig::Completion::ToolCall.from_wire("", function).id.provider.should be_nil
  end

  it "keeps tool-result correlation, name, and ordered content separate" do
    result = Crig::Completion::ToolResult.new(
      Crig::Completion::CallId.from_wire("call_abc"),
      "weather",
      [
        Crig::Completion::ToolResultContent.text("sunny"),
        Crig::Completion::ToolResultContent.json(JSON.parse(%({"degrees":72}))),
      ],
    )

    result.call.wire.should eq("call_abc")
    result.name.should eq("weather")
    result.content.size.should eq(2)
    result.to_json.should eq(%({"call":{"provider":"call_abc"},"name":"weather","content":[{"type":"text","text":"sunny"},{"type":"json","value":{"degrees":72}}]}))

    round_trip = Crig::Completion::ToolResult.from_json(result.to_json)
    round_trip.call.wire.should eq("call_abc")
    round_trip.name.should eq("weather")
    round_trip.content[1].as_json?.should eq(JSON.parse(%({"degrees":72})))
  end

  it "carries response identity and reconciles stop when output contains a tool call" do
    choice = Crig::OneOrMany(Crig::Completion::AssistantContent).one(
      Crig::Completion::AssistantContent.tool_call("call_abc", "get_weather", JSON.parse("{}"))
    )
    response = Crig::Completion::CompletionResponse(String).new(
      choice,
      Crig::Completion::Usage.new,
      "raw-provider-response",
      message_id: "msg_123",
      response_id: "resp_123",
      provider_request_id: "req_123",
      finish_reason: Crig::Completion::FinishReason.from_wire("stop"),
    )

    response.identity.message_id.should eq("msg_123")
    response.identity.response_id.should eq("resp_123")
    response.identity.provider_request_id.should eq("req_123")
    response.finish_reason.not_nil!.kind.tool_calls?.should be_true
  end

  it "uses ordered arrays at v0.42 completion and message boundaries" do
    message = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::Assistant,
      [Crig::Completion::AssistantContent.text("one").as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)],
    )
    request = Crig::Completion::Request::CompletionRequest.new([message])
    response = Crig::Completion::CompletionResponse(String).new(
      [Crig::Completion::AssistantContent.text("two")],
      Crig::Completion::Usage.new,
      "{}",
    )

    message.content.should be_a(Array(Crig::Completion::UserContent | Crig::Completion::AssistantContent))
    request.chat_history.should be_a(Array(Crig::Completion::Message))
    response.choice.should be_a(Array(Crig::Completion::AssistantContent))
  end
end
