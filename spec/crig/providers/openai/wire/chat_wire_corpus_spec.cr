require "../../../../spec_helper"

# Ported from `providers/openai/wire/chat/tests.rs` (v0.44.0): the cells the
# recorded text/tool-call folds and the mode-split body left unported — the
# `[DONE]` finish policy, the rebuilt streamed document, a gateway's bare
# string, OpenRouter's file-id placeholder, streamed reasoning details, pi's
# call-id normalization, and the calls a reply keeps rather than dropping.
#
# `a_gateway_may_answer_with_a_bare_string` is the same upstream cell as the
# unary/replay cells in `chat_unary_body_spec.cr` and `chat_mira_replay_spec.cr`
# (the ledger row points there), so it is not restated here.
private alias CtC = Crig::Completion
private alias CtW = Crig::Providers::OpenAI::Wire
private alias CtChat = Crig::Providers::OpenAI::Wire::Chat

private def ct_wire : CtChat::ChatWire
  Crig::Providers::OpenAI::OpenAIConfig.with_key(CtW::Dialects::OPENAI, "sk-test").chat("gpt-4.1-nano")
end

private def ct_chat(dialect : CtW::Dialect, model : String) : CtChat::ChatWire
  Crig::Providers::OpenAI::OpenAIConfig.with_key(dialect, "k").chat(model)
end

# `chunks` as the frames of one stream. The `[DONE]` terminator is the
# caller's, as upstream states it per cell.
private def ct_stream(wire : CtChat::ChatWire, chunks : Array(String)) : CtC::CompletionResponse(JSON::Any)
  extension_streamed_reply(wire, extension_chat_stream(chunks))
end

# A gateway whose quirks end a `[DONE]` stream that names no finish reason.
private def ct_lenient_wire : CtChat::ChatWire
  dialect = CtW::Dialect
    .gateway("acme", "https://api.acme.test/v1", "ACME_API_KEY")
    .with_quirks(CtW::Quirks.new(chat: CtChat::Quirks.openai.done_without_finish_reason))
  Crig::Providers::OpenAI::OpenAIConfig.with_key(dialect, "k").chat("m")
end

private def ct_lenient_stream(body : Array(String)) : CtC::CompletionResponse(JSON::Any)
  ct_stream(ct_lenient_wire, body)
end

# The last value of a top-level `field` across the recorded text stream's
# chunks, so an assertion follows the fixture's own bytes.
private def ct_recorded_chunk_field(field : String) : String
  body = Crig::Cassette.load("openai/raw_stream_capture_matrix/chat_stream_raw_round_trips_typed")
    .interactions.first.response.body
  values = body.lines.compact_map do |line|
    data = line.strip
    next unless data.starts_with?("data:")

    chunk = begin
      JSON.parse(data[5..].strip)
    rescue JSON::ParseException
      next
    end
    chunk[field]?.try(&.as_s?)
  end
  values.last? || raise "the recorded chunks carry #{field}"
end

# The message the `wire` sends back for `turn`: the second message of a
# request that continues it, adapted the way a request without tools adapts its
# history (upstream `replayed`).
private def ct_replayed(
  wire : CtChat::ChatWire,
  turn : CtC::AssistantMessage,
) : JSON::Any
  target = wire.describe.replay.as(CtC::History::ReplayTarget)
  history = CtC::History.adapt([
    CtC::Message.user("and then?"),
    CtC::Message.assistant(turn),
    CtC::Message.tool_result(CtC::CallId.from_wire("call_probe"), "add", "1"),
  ], target)
  request = CtC::Request::CompletionRequest.new(chat_history: history)
  encoded = wire.encode(request, Crig::Wire::Mode::Unary).as(Crig::Wire::Encoded)
  bytes = encoded.body.bytes || raise "a chat body is bytes"
  JSON.parse(String.new(bytes))["messages"][1]
end

describe "OpenAI Chat wire stream finish policy" do
  it "fails a stream whose [DONE] names no finish reason" do
    error = expect_raises(Crig::ProviderError) do
      ct_stream(ct_wire, [chat_chunk(%({"content":"hi"})), CHAT_DONE])
    end
    error.truncated?.should be_true
  end

  it "ends a text turn at the quirk's [DONE] as a stop" do
    response = ct_lenient_stream([chat_chunk(%({"content":"complete answer"})), CHAT_DONE])
    response.finish_reason.should eq(CtC::FinishReason.new(CtC::FinishReason::Kind::Stop))
    response.choice.map(&.canonical).should eq([CtC::AssistantContent.text("complete answer")])
  end

  it "ends a tool-call turn at the quirk's [DONE] as tool calls" do
    response = ct_lenient_stream([
      chat_call(0, "call_1", "read", %({"path")),
      chat_call(0, nil, nil, %(:"README.md"})),
      CHAT_DONE,
    ])
    response.finish_reason.should eq(CtC::FinishReason.new(CtC::FinishReason::Kind::ToolCalls))
    calls = chat_calls(response)
    calls.size.should eq(1)
    calls[0].function.name.should eq("read")
    calls[0].function.arguments_value.should eq(JSON.parse(%({"path": "README.md"})))
  end

  it "still fails a stream with no chunk before the quirk's [DONE]" do
    bodys = [[CHAT_DONE], [%("noise"), CHAT_DONE]]
    bodys.each do |body|
      error = expect_raises(Crig::ProviderError) { ct_lenient_stream(body) }
      error.truncated?.should be_true
    end
  end

  it "does not end a stream that stops without the sentinel" do
    error = expect_raises(Crig::ProviderError) do
      ct_lenient_stream([chat_chunk(%({"content":"hi"}))])
    end
    error.truncated?.should be_true
  end
end

describe "OpenAI Chat wire rebuilt document" do
  it "reads a streamed reply back as the unary document" do
    folded = extension_streamed_reply(
      ct_wire,
      extension_recorded_stream("openai/raw_stream_capture_matrix/chat_stream_raw_round_trips_typed"),
    )

    document = folded.raw_response
    usage = document["usage"]
    usage["prompt_tokens"].as_i.should eq(15)
    usage["completion_tokens"].as_i.should eq(1)
    usage["total_tokens"].as_i.should eq(16)
    document["model"].as_s.should eq("gpt-4.1-nano-2025-04-14")
    document["id"].as_s.should eq(ct_recorded_chunk_field("id"))
    document["object"].as_s.should eq("chat.completion")
    document["choices"][0]["finish_reason"].as_s.should eq("stop")
    document["choices"][0]["message"]["content"].as_s.should eq("pong")
    document["choices"][0]["message"]["role"].as_s.should eq("assistant")

    # The provider-native fields the wire does not normalize sit where the
    # unary body has them.
    document["service_tier"].as_s.should eq("default")
    document["system_fingerprint"].as_s.should eq(ct_recorded_chunk_field("system_fingerprint"))
    # Stream padding is not part of the document.
    document["obfuscation"]?.should be_nil

    # And the normalized view agrees with it.
    folded.usage.input_tokens.should eq(15)
    folded.model.should eq("gpt-4.1-nano-2025-04-14")
  end
end

describe "OpenAI Chat wire request shapes" do
  it "gives OpenRouter a placeholder for a file-id document" do
    body = ->(wire : CtChat::ChatWire) do
      request = CtC::Request::CompletionRequest.new(
        chat_history: [CtC::Message.user([CtC::UserContent.document_file_id("file-abc")])],
      )
      extension_encoded_body(wire, request, Crig::Wire::Mode::Unary).to_json
    end

    openrouter = body.call(ct_chat(CtW::Dialects::OPENROUTER, "openai/gpt-4o"))
    openrouter.should contain(CtC::History::DOCUMENT_UNSENDABLE)
    openrouter.should_not contain("file-abc")

    openai = body.call(ct_wire)
    openai.should contain(%("file_id":"file-abc"))
  end
end

describe "OpenAI Chat wire reasoning and calls" do
  it "keeps a streamed reasoning detail's id, format and kind" do
    summary = ->(text : String) do
      chat_chunk(
        %({"reasoning":#{text.to_json},"reasoning_details":[{"type":"reasoning.summary",) +
        %("format":"openai-responses-v1","index":0,"summary":#{text.to_json}}]}),
      )
    end
    response = ct_stream(
      ct_chat(CtW::Dialects::OPENROUTER, "m"),
      [
        summary.call("Weighing "),
        summary.call("it up"),
        chat_chunk(
          %({"reasoning_details":[{"type":"reasoning.encrypted","id":"rs_1",) +
          %("format":"openai-responses-v1","index":0,"data":"gAAA"}]}),
        ),
        chat_chunk(%({"content":"done"}), "stop"),
        CHAT_DONE,
      ],
    )

    reasoning = chat_reasoning(response).first
    reasoning.text.should eq("Weighing it up")
    item = reasoning.native.try(&.item) || raise "the block keeps its fields"
    item["reasoning_details"].should eq(JSON.parse(<<-JSON))
      [{"type": "reasoning.summary", "format": "openai-responses-v1", "index": 0,
        "summary": "Weighing it up"},
       {"type": "reasoning.encrypted", "id": "rs_1", "format": "openai-responses-v1",
        "index": 0, "data": "gAAA"}]
      JSON
    item["reasoning"].should eq("Weighing it up")
  end

  it "normalizes foreign call ids the way pi does" do
    openai = ct_wire.describe.replay.as(CtChat::ReplayTarget)
    openai.normalize_tool_call_id("call_abc123", "gpt-4.1-nano", nil).should eq("call_abc123")
    # OpenAI's own ids are cut to 40; nothing else about them changes.
    openai.normalize_tool_call_id(
      "toolu_01ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghij", "gpt-4.1-nano", nil,
    ).should eq("toolu_01ABCDEFGHIJKLMNOPQRSTUVWXYZabcdef")
    openai.normalize_tool_call_id("a.b:c", "gpt-4.1-nano", nil).should eq("a.b:c")
    # A Responses `call|item` id joins its sanitized halves, hashed past 40.
    openai.normalize_tool_call_id("call_1|fc+ab/c", "gpt-4.1-nano", nil).should eq("call_1_fc_ab_c")
    openai.normalize_tool_call_id(
      "call_abcdefghijklmnopqrstuvwxyz0123|fc_0123456789abcdefghijklmnopqrstuvwxyz",
      "gpt-4.1-nano",
      nil,
    ).should eq("call_abcdefghijklmnopqrstuvwxyz_7gi8bx11")

    # Any other dialect keeps the id.
    deepseek = ct_chat(CtW::Dialects::DEEPSEEK, "m").describe.replay.as(CtChat::ReplayTarget)
    deepseek.normalize_tool_call_id(
      "toolu_01ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghij", "m", nil,
    ).should eq("toolu_01ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghij")

    mistral = ct_chat(CtW::Dialects::MISTRAL, "m").describe.replay.as(CtChat::ReplayTarget)
    mistral.normalize_tool_call_id("abc123XYZ", "m", nil).should eq("abc123XYZ")
    mistral.normalize_tool_call_id("call_abc123", "m", nil).should eq("call_abc123")
  end

  it "never drops a malformed or unknown call silently" do
    # A streamed function call that never gets a name is dropped, since nothing
    # can answer it.
    nameless = ct_stream(ct_wire, [
      chat_chunk(
        %({"tool_calls":[{"index":0,"id":"call_1","type":"function",) +
        %("function":{"arguments":"{}"}}]}),
        "tool_calls",
      ),
    ])
    nameless.choice.should be_empty

    # A custom call is a call whose arguments are its `{"input"}`, kept with its
    # item.
    custom = ct_stream(ct_wire, [
      chat_chunk(
        %({"tool_calls":[{"index":0,"id":"call_1","type":"custom",) +
        %("custom":{"name":"grep","input":"x"}}]}),
        "tool_calls",
      ),
    ])
    call = chat_calls(custom).first
    call.function.name.should eq("grep")
    call.function.arguments_value.should eq(JSON.parse(%({"input": "x"})))
    call.native.try(&.item["type"]).should eq(JSON.parse(%("custom")))

    # A call of a kind rig cannot answer is kept but never sent back.
    invented = ct_stream(ct_wire, [
      chat_chunk(
        %({"tool_calls":[{"index":0,"id":"call_1","type":"x_rig_invented",) +
        %("x_rig_invented":{"name":"grep"}}]}),
        "tool_calls",
      ),
    ])
    invented.choice.size.should eq(1)
    invented.choice[0].kind.opaque?.should be_true
    invented.choice[0].opaque.try(&.replay?).should be_false
    invented.choice[0].opaque.try(&.item["type"]).should eq(JSON.parse(%("x_rig_invented")))

    # Content of no content type is read leniently, as nothing.
    numeric = ct_stream(ct_wire, [chat_chunk(%({"content":42}), "stop"), CHAT_DONE])
    numeric.choice.should be_empty
  end

  it "replays an invented call field and not an invented message field" do
    whole = [
      %q({"id":"chatcmpl-items","model":"gpt-4.1-nano","object":"chat.completion",) +
      %q("choices":[{"index":0,"finish_reason":"tool_calls","message":{"role":"assistant",) +
      %q("content":"adding","x_message_probe":[{"kind":"invented"}],) +
      %q("tool_calls":[{"id":"call_probe","type":"function",) +
      %q("function":{"name":"add","arguments":"{\"x\":1}"},) +
      %q("x_call_probe":{"kept":true}}]}}]}),
    ]
    streamed = [
      chat_chunk(%({"role":"assistant","content":"add"})),
      chat_chunk(%({"content":"ing","x_message_probe":[{"kind":"invented"}]})),
      chat_chunk(
        %q({"tool_calls":[{"index":0,"id":"call_probe","type":"function",) +
        %q("function":{"name":"add","arguments":"{\"x\""},) +
        %q("x_call_probe":{"kept":true}}]}),
      ),
      chat_chunk(%({"tool_calls":[{"index":0,"function":{"arguments":":1}"}}]})),
      chat_chunk("{}", "tool_calls"),
    ]

    wire = ct_wire
    unary = ChatNativeHistory.decode(wire, whole)
    stream = ChatNativeHistory.decode(wire, streamed + [CHAT_DONE], streamed: true)
    stream.choice.should eq(unary.choice)

    [unary, stream].each do |response|
      turn = response.head.with_content(response.choice)
      call = turn.content.compact_map(&.native_item)
        .find(&.as_h?.try(&.has_key?("x_call_probe")))
      call.should_not be_nil
      call.not_nil!["x_call_probe"]["kept"].should eq(JSON.parse(%(true)))

      replayed = ct_replayed(wire, turn)
      replayed["x_message_probe"]?.should be_nil
      replayed["tool_calls"][0]["x_call_probe"]["kept"].should eq(JSON.parse(%(true)))
      replayed["content"].as_s.should eq("adding")
    end
  end
end
