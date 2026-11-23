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
      reasoning: Crig::Completion::Reasoning.new_with_signature("check forecast", "sig_123").with_id("reason_123"),
    )
    image = Crig::Completion::AssistantContent.image_base64("YWJj", Crig::Completion::ImageMediaType::PNG)

    # The variant names are serde's lowercase ones, so a tool call is
    # `toolcall`: v0.43 renamed the tag v0.42 wrote as `tool_call`.
    tool_call.to_json.should eq(%({"type":"toolcall","id":"call_abc","function":{"name":"get_weather","arguments":{"city":"Denver"}}}))
    reasoning.to_json.should eq(%({"type":"reasoning","id":"reason_123","content":[{"type":"text","content":{"text":"check forecast","signature":"sig_123"}}]}))
    # A media type stores as serde's lowercase name, not the variant's.
    image.to_json.should eq(%({"type":"image","data":{"type":"base64","value":"YWJj"},"media_type":"png"}))

    Crig::Completion::AssistantContent.from_json(tool_call.to_json).tool_call.not_nil!.function.name.should eq("get_weather")
    Crig::Completion::AssistantContent.from_json(reasoning.to_json).reasoning.not_nil!.first_signature.should eq("sig_123")
    Crig::Completion::AssistantContent.from_json(image.to_json).image.not_nil!.media_type.should eq(Crig::Completion::ImageMediaType::PNG)
  end

  it "keeps non-empty provider extras in the named additional_params field" do
    params = JSON.parse(%({"citations":["citation-1"]}))
    assistant = Crig::Completion::AssistantContent.text("cited", params)

    assistant.to_json.should eq(%({"type":"text","text":"cited","additional_params":{"citations":["citation-1"]}}))
    Crig::Completion::AssistantContent.from_json(assistant.to_json).text.not_nil!.additional_params.should eq(params)

    Crig::Completion::Text.new("empty", JSON.parse("{}")).additional_params.should be_nil
    Crig::Completion::Text.from_json(%({"text":"null","additional_params":null})).additional_params.should be_nil
    Crig::Completion::Text.from_json(%({"text":"future","future_field":1})).additional_params.should be_nil
    Crig::Completion::Image.url("https://example.test/image.png", additional_params: JSON.parse("{}")).additional_params.should be_nil
    Crig::Completion::Audio.url("https://example.test/audio.mp3", additional_params: JSON.parse("{}")).additional_params.should be_nil
    Crig::Completion::Video.url("https://example.test/video.mp4", additional_params: JSON.parse("{}")).additional_params.should be_nil
    Crig::Completion::Document.url("https://example.test/document.pdf", additional_params: JSON.parse("{}")).additional_params.should be_nil

    expect_raises(Crig::Completion::MessageError) do
      Crig::Completion::Text.new("invalid", JSON.parse("[]"))
    end
  end

  it "keeps provider call and item identities separate from the tool handle" do
    function = Crig::Completion::ToolFunction.new("get_weather", JSON.parse(%({"city":"Denver"})))
    call = Crig::Completion::ToolCall.from_dual_wire("fc_123", "call_abc", function)

    call.id.should eq("call_abc")
    call.provider.not_nil!.call_id.should eq("call_abc")
    call.provider.not_nil!.item_id.should eq("fc_123")
    call.to_json.should eq(%({"id":"call_abc","provider":{"call_id":"call_abc","item_id":"fc_123"},"function":{"name":"get_weather","arguments":{"city":"Denver"}}}))

    round_trip = Crig::Completion::ToolCall.from_json(call.to_json)
    round_trip.provider.not_nil!.call_id.should eq("call_abc")
    round_trip.provider.not_nil!.item_id.should eq("fc_123")

    # The pre-v0.43 `call_id` key names nothing recoverable under v0.43's
    # identity, so a document carrying it no longer loads (upstream
    # `legacy_call_id_key_cannot_recover_an_untagged_identity`). The v0.42
    # promise that it did is retired with the field.
    expect_raises(Crig::Completion::MessageError, /provider/) do
      Crig::Completion::ToolCall.from_json(%({"id":"minted","call_id":"call_legacy","function":{"name":"get_weather","arguments":{}}}))
    end

    Crig::Completion::ToolCall.new("", function).id.should_not be_empty
    idless = Crig::Completion::ToolCall.from_dual_wire("", "", function)
    idless.id.should_not be_empty
    idless.provider.should be_nil
  end

  it "keeps tool-result correlation, provider identity, name, and ordered content separate" do
    result = Crig::Completion::ToolResult.new(
      "call_abc",
      "weather",
      [
        Crig::Completion::ToolResultContent.text("sunny"),
        Crig::Completion::ToolResultContent.json(JSON.parse(%({"degrees":72}))),
      ],
      Crig::Completion::ProviderCallId.new("call_abc", "fc_123"),
    )

    result.call.should eq("call_abc")
    result.name.should eq("weather")
    result.provider.not_nil!.item_id.should eq("fc_123")
    result.content.size.should eq(2)
    result.wire_call_id.should eq("call_abc")
    result.to_json.should eq(%({"call":"call_abc","provider":{"call_id":"call_abc","item_id":"fc_123"},"name":"weather","content":[{"type":"text","text":"sunny"},{"type":"json","value":{"degrees":72}}]}))

    round_trip = Crig::Completion::ToolResult.from_json(result.to_json)
    round_trip.call.should eq("call_abc")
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
