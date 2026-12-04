require "../../spec_helper"

private alias StoredC = Crig::Completion

private def stored_offset_text
  range = StoredC::DocumentRange.chars((UInt64::MAX - 1)...UInt64::MAX)
  location = StoredC::SourceLocation.document(3_u32, "document", range)
  source = StoredC::Source.new(location).title("Source")
  text = StoredC::Text.new("answer")
  citation = StoredC::Citation.new([source])
  citation.span = text.span(0...6)
  text.with_citations([citation])
end

private def stored_offset_assistant
  StoredC::AssistantContent.new(StoredC::AssistantContent::Kind::Text, text: stored_offset_text)
    .with_native(JSON.parse(%q({"id":"message","payload":"answer","extra":true})))
end

private def stored_offset_user
  StoredC::UserContent.new(StoredC::UserContent::Kind::Text, text: stored_offset_text)
end

private def stored_offset_result
  text = StoredC::ToolResultContent.new(StoredC::ToolResultContent::Kind::Text, text: stored_offset_text)
  StoredC::ToolResult.new(Crig::Completion::CallId.from_wire("call_1"), "lookup", [text], error: true)
end

private struct StoredOffsetSession
  include JSON::Serializable
  getter messages : Array(StoredC::Message)
  getter turns : Array(StoredC::AssistantMessage)
  getter results : Array(StoredC::ToolResult)

  def initialize(@messages, @turns, @results)
  end
end

describe "full-width citation offsets in stored history" do
  it "preserves both adjacent UInt64 endpoints through every tagged text wrapper" do
    assistant = stored_offset_assistant
    user = stored_offset_user
    result = StoredC::ToolResultContent.new(StoredC::ToolResultContent::Kind::Text, text: stored_offset_text)
    loaded = [StoredC::AssistantContent.from_json(assistant.to_json).text, StoredC::UserContent.from_json(user.to_json).text, StoredC::ToolResultContent.from_json(result.to_json).text]
    loaded.each do |text|
      citation = text.try(&.citations.first) || raise "citation"
      within = citation.sources[0].location.within || raise "range"
      within.start.should eq(UInt64::MAX - 1)
      within.end.should eq(UInt64::MAX)
    end
    StoredC::AssistantContent.from_json(assistant.to_json).to_json.should eq(assistant.to_json)
    StoredC::UserContent.from_json(user.to_json).to_json.should eq(user.to_json)
    StoredC::ToolResultContent.from_json(result.to_json).to_json.should eq(result.to_json)
  end

  it "round trips a tool result directly and through a user tool-result part" do
    result = stored_offset_result
    StoredC::ToolResult.from_json(result.to_json).should eq(result)
    part = StoredC::UserContent.new(StoredC::UserContent::Kind::ToolResult, tool_result: result)
    StoredC::UserContent.from_json(part.to_json).should eq(part)
  end

  it "round trips assistant and user messages without narrowing their nested text" do
    assistant = StoredC::Message.assistant(StoredC::AssistantMessage.new([stored_offset_assistant], StoredC::Origin.new("openai.chat", "openai", "gpt-4o"), StoredC::StopReason.tool_use))
    user = StoredC::Message.user([stored_offset_user, StoredC::UserContent.new(StoredC::UserContent::Kind::ToolResult, tool_result: stored_offset_result)])
    messages = [StoredC::Message.system("system"), assistant, user]
    Array(StoredC::Message).from_json(messages.to_json).to_json.should eq(messages.to_json)
  end

  it "round trips enclosing typed assistant turns and session containers" do
    turn = StoredC::AssistantMessage.new([stored_offset_assistant])
    StoredC::AssistantMessage.from_json(turn.to_json).should eq(turn)
    session = StoredOffsetSession.new([StoredC::Message.assistant(turn), StoredC::Message.user([stored_offset_user])], [turn], [stored_offset_result])
    StoredOffsetSession.from_json(session.to_json).to_json.should eq(session.to_json)
  end

  it "dispatches late tags and skips unknown full-width fields" do
    document = %({"content":[#{stored_offset_assistant.to_json}],"ignored":{"offset":18446744073709551615},"origin":null,"stop":null,"role":"assistant"})
    message = StoredC::Message.from_json(document)
    message.origin.should be_nil
    message.stop.should be_nil
    message.content[0].as(StoredC::AssistantContent).text.should eq(stored_offset_assistant.text)
    part = %({"ignored":18446744073709551615,#{stored_offset_user.to_json.lchop('{')})
    StoredC::UserContent.from_json(part).should eq(stored_offset_user)
    StoredC::Message.from_json(%q({"ignored":18446744073709551615,"content":"sys","role":"system"})).rag_text.should eq("sys")
  end

  it "preserves stale native and citation fingerprints across restored edits" do
    part = stored_offset_assistant
    raw = part.to_json.sub(%q("text":"answer"), %q("text":"edited"))
    loaded = StoredC::AssistantContent.from_json(raw)
    loaded.text.try(&.citations).should eq([] of StoredC::Citation)
    loaded.native_item.should be_nil
    loaded.stale_item.should eq(part.native_item)
  end

  it "drops malformed citation lists and stored spans without failing the message" do
    malformed = %q({"type":"text","text":"answer","citations":{"list":"not a list","ignored":18446744073709551615}})
    wrapped = %({"role":"assistant","content":[#{malformed}]})
    message = StoredC::Message.from_json(wrapped)
    message.content[0].as(StoredC::AssistantContent).text.try(&.citations).should eq([] of StoredC::Citation)
    overrun = stored_offset_assistant.to_json.sub(%q("span":{"start":0,"end":6}), %q("span":{"start":0,"end":99}))
    StoredC::AssistantContent.from_json(overrun).text.try(&.citations).should eq([] of StoredC::Citation)
  end

  it "keeps adjacent non-text tool results and media unchanged" do
    result = StoredC::ToolResult.new(Crig::Completion::CallId.from_wire("call_1"), "lookup", [StoredC::ToolResultContent.json(JSON::Any.new(nil)), StoredC::ToolResultContent.text("literal")])
    StoredC::ToolResult.from_json(result.to_json).should eq(result)
    image = StoredC::Image.url("https://example.com/image.png", StoredC::ImageMediaType::PNG)
    assistant = StoredC::AssistantContent.new(StoredC::AssistantContent::Kind::Image, image: image)
    StoredC::AssistantContent.from_json(assistant.to_json).should eq(assistant)
    user = StoredC::UserContent.new(StoredC::UserContent::Kind::Image, image: image)
    StoredC::UserContent.from_json(user.to_json).should eq(user)
  end

  it "retains tag and required-content failures" do
    [%q({"role":"future","content":[]}), %q({"role":"user","content":{}}), %q({"role":"system","content":null})].each do |raw|
      expect_raises(StoredC::MessageError) { StoredC::Message.from_json(raw) }
    end
    [%q({"text":"answer"}), %q({"type":"future"}), %q({"type":"text"})].each do |raw|
      expect_raises(StoredC::MessageError) { StoredC::AssistantContent.from_json(raw) }
    end
    expect_raises(StoredC::MessageError) { StoredC::UserContent.from_json(%q({"type":"text"})) }
    expect_raises(StoredC::MessageError) { StoredC::ToolResult.from_json(%q({"call":"a","name":"f","content":[],"is_error":null})) }
  end

  it "round trips a stored completion request containing cited history" do
    message = StoredC::Message.assistant(StoredC::AssistantMessage.new([stored_offset_assistant]))
    request = StoredC::Request::CompletionRequest.new(chat_history: [StoredC::Message.user("q"), message], model: "gpt-4o", max_tokens: 20_i64, temperature: 1.0)
    restored = StoredC::Request::CompletionRequest.from_json(request.to_json)
    restored.to_json.should eq(request.to_json)
    restored.chat_history[1].content[0].as(StoredC::AssistantContent).text.try(&.citations[0].sources[0].location.within.try(&.end)).should eq(UInt64::MAX)
  end
end
