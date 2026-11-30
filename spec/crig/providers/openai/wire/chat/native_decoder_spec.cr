require "../../../../../spec_helper"

private alias CNR = ChatNativeHistory
private alias CNChat = Crig::Providers::OpenAI::Wire::Chat
private alias CNCore = Crig::Completion

describe "Chat native decoder edge cases" do
  it "preserves unknown parts and image data as separate native blocks" do
    message = JSON.parse(%q({"role":"assistant","content":[{"type":"text","text":"a"},{"type":"image_url","image_url":{"url":"data:image/png;base64,YQ=="}},{"type":"future","opaque":7},{"type":"text","text":"b"}]}))
    response = CNR.decode(CNR.wire, [CNR.whole(message)])
    response.choice.map(&.kind.to_s).should eq(%w[Text Image Opaque Text])
    response.choice[1].image.try(&.data.string_value).should eq("YQ==")
    response.choice[1].image.try(&.media_type).should eq(CNCore::ImageMediaType::PNG)
    response.choice[1].native_item.should eq(message["content"][1])
    response.choice[2].opaque.try(&.item).should eq(message["content"][2])
    response.choice[2].opaque.try(&.replay?).should be_true
  end

  it "cites references on the preceding text and annotations on the first" do
    message = JSON.parse(%q({"role":"assistant","content":[{"type":"text","text":"one"},{"type":"reference","reference_ids":["doc",42]},{"type":"text","text":"two"}],"annotations":[{"type":"url_citation","url_citation":{"url":"https://a","title":"A","content":"quoted"}}]}))
    response = CNR.decode(CNR.wire(Crig::Providers::OpenAI::Wire::Dialects::MISTRAL, "magistral-medium-latest"), [CNR.whole(message)])
    response.choice.map(&.kind.to_s).should eq(%w[Text Opaque Text])
    citations = response.choice[0].text.try(&.citations) || raise "text"
    citations.size.should eq(2)
    citations[0].sources.map(&.location.id).should eq(["doc", "42"])
    citations[1].sources[0].location.url.should eq("https://a")
    citations[1].sources[0].cited_text.should eq("quoted")
    response.choice[2].text.try(&.citations).should eq([] of CNCore::Citation)
  end

  it "uses last-stated URL lists once and leniently reads split reported costs" do
    frame = JSON.parse(CNR.chunk(JSON.parse(%q({"content":"answer"}))))
    frame.as_h["citations"] = JSON.parse(%q(["https://a",""]))
    frame.as_h["search_results"] = JSON.parse(%q([{"url":"https://a","title":"A"}]))
    frame.as_h["venice_parameters"] = JSON.parse(%q({"web_search_citations":[{"url":"https://v","content":"V"}]}))
    frame.as_h["web_search"] = JSON.parse(%q([{"link":"https://z","title":"Z"}]))
    terminal = JSON.parse(CNR.chunk(JSON.parse("{}"), "stop"))
    %w[citations search_results venice_parameters web_search].each { |key| terminal.as_h[key] = frame[key] }
    terminal.as_h["usage"] = JSON.parse(%q({"prompt_tokens":"wrong","completion_tokens":-1,"total_tokens":10,"cost":{"input_tokens_cost":0.1,"output_tokens_cost":0.2,"request_cost":0.05,"total_cost":0.35}}))
    response = CNR.decode(CNR.wire, [frame.to_json, terminal.to_json, "[DONE]"], true)
    text = response.choice[0].text || raise "text"
    text.citations.map { |citation| citation.sources[0].location.url }.should eq(["https://a", "https://v", "https://z"])
    response.usage.input_tokens.should be_nil
    response.usage.output_tokens.should eq(10)
    response.usage.cost.should eq(CNCore::Cost.new(total: 0.35, input: 0.1, output: 0.2))
    refolded = CNR.decode(CNR.wire, [response.raw.to_json])
    refolded.choice.should eq(response.choice)
    refolded.usage.should eq(response.usage)
  end

  it "keeps unknown calls opaque and never replayable" do
    response = CNR.decode(CNR.wire, [CNR.whole(JSON.parse(%q({"role":"assistant","tool_calls":[{"id":"hosted","type":"future","x":7}]})), "tool_calls")])
    response.choice.size.should eq(1)
    response.choice[0].opaque.try(&.replay?).should be_false
    response.choice[0].opaque.try(&.item).should eq(JSON.parse(%q({"id":"hosted","type":"future","x":7})))
  end

  it "requires a finish before DONE unless the dialect explicitly omits it" do
    frames = [CNR.chunk(JSON.parse(%q({"content":"answer"}))), "[DONE]"]
    error = expect_raises(Crig::ProviderError) { CNR.decode(CNR.wire, frames, true) }
    error.truncated?.should be_true
    quirks = CNChat::Quirks.new(done_without_finish_reason: true)
    dialect = Crig::Providers::OpenAI::Wire::Dialect.new(name: "test-chat", base_url: "https://chat.invalid", api_key_env: "CHAT_KEY", quirks: Crig::Providers::OpenAI::Wire::Quirks.new(chat: quirks))
    response = CNR.decode(CNR.wire(dialect), frames, true)
    response.finish_reason.try(&.kind.stop?).should be_true
  end

  it "merges fragments without erasing values, signatures or changing JSON types" do
    first = JSON.parse(%q({"arguments":"null","id":"first","value":1,"nested":{"signature":"sig"},"content":"a"}))
    second = JSON.parse(%q({"arguments":"{}","id":"","value":1.5,"nested":{"signature":"sig2"},"content":[{"type":"text","text":"b"}],"empty":null}))
    CNChat::Fragments.merge(first.as_h, second.as_h)
    first.should eq(JSON.parse(%q({"arguments":"{}","id":"first","value":1.5,"nested":{"signature":"sig2"},"content":[{"type":"text","text":"ab"}],"empty":null})))
  end

  it "uses Z.AI's declared finish vocabulary before the shared one" do
    wire = CNR.wire(Crig::Providers::OpenAI::Wire::Dialects::ZAI, "glm-4.6")
    [{"model_context_window_exceeded", CNCore::FinishReason::Kind::Length}, {"sensitive", CNCore::FinishReason::Kind::ContentFilter}].each do |(reason, kind)|
      response = CNR.decode(wire, [CNR.whole(JSON.parse(%q({"role":"assistant","content":"answer"})), reason)])
      response.finish_reason.try(&.kind).should eq(kind)
    end
  end
end
