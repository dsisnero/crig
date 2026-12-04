require "../../../../support/gemini_interactions_native"

private alias IB = GeminiInteractionsNative

describe "pinned Interactions request originals" do
  it "creates the simple request with system instruction, typed fields and required tool choice" do
    request = IB::C::Request::CompletionRequestBuilder.from_prompt("Hello").preamble("Be precise.").temperature(0.7).max_tokens(128).tool_choice(IB::C::ToolChoice.required).build
    body = IB.sent(request)
    body["model"].as_s.should eq(IB::MODEL)
    body.as_h.has_key?("agent").should be_false
    body["stream"].as_bool.should be_false
    body["system_instruction"].as_s.should eq("Be precise.")
    body["generation_config"].should eq(JSON.parse(%({"temperature":0.7,"max_output_tokens":128,"tool_choice":"any"})))
    body["input"].should eq(JSON.parse(%([{"type":"user_input","content":[{"type":"text","text":"Hello"}]}])))
  end

  it "merges raw config, agent config and every provider tool without a typed parser" do
    tools = JSON.parse(%([{"type":"google_search"},{"type":"url_context"},{"type":"code_execution"},{"type":"computer_use","environment":"browser","excluded_predefined_functions":["shell"]},{"type":"mcp_server","name":"github","url":"https://example.com/mcp","headers":{"Authorization":"Bearer token"},"allowed_tools":{"mode":"validated","tools":["issues.list"]}},{"type":"file_search","file_search_store_names":["kb"],"top_k":5,"metadata_filter":"kind = 'policy'"}])).as_a
    params = JSON.parse({"tools" => tools, "agent" => "research", "agent_config" => {"type" => "deep-research", "thinking_summaries" => "auto"}, "generation_config" => {"tool_choice" => {"allowed_tools" => {"mode" => "validated", "tools" => ["lookup"]}}}}.to_json)
    request = IB.request(params: params, temperature: 0.7)
    body = IB.sent(request)
    body["tools"].should eq(JSON::Any.new(tools))
    body["generation_config"]["temperature"].as_f.should eq(0.7)
    body["generation_config"]["tool_choice"].should eq(params["generation_config"]["tool_choice"])
    body["agent_config"].should eq(params["agent_config"])
    body.as_h.has_key?("model").should be_false
  end

  it "sends audio, prose documents and URL video in their native forms" do
    message = IB::C::Message.user([
      IB::C::UserContent.audio_base64("audiodata", IB::C::AudioMediaType::MP3),
      IB::C::UserContent.document_text("plain text document", IB::C::DocumentMediaType::TXT),
      IB::C::UserContent.new(IB::C::UserContent::Kind::Video, video: IB::C::Video.new(IB::C::DocumentSourceKind.url("https://example.com/video.mp4"), IB::C::VideoMediaType::MP4)),
    ])
    parts = IB.sent(IB.request([message]))["input"][0]["content"]
    parts.should eq(JSON.parse(%([{"type":"audio","data":"audiodata","mime_type":"audio/mp3"},{"type":"text","text":"plain text document"},{"type":"video","uri":"https://example.com/video.mp4","mime_type":"video/mp4"}])))
  end

  it "rejects malformed raw parameters and a response format without its MIME type" do
    [JSON.parse("[]"), JSON.parse(%({"tools":1})), JSON.parse(%({"response_format":{"type":"json_schema"}}))].each do |params|
      expect_raises(Crig::EncodeError) { IB.sent(IB.request(params: params)) }
    end
    params = JSON.parse(%({"response_format":{"type":"json_schema"},"response_mime_type":"application/json","generation_config":{"future":{"nested":1}}}))
    IB.sent(IB.request(params: params))["generation_config"].should eq(params["generation_config"])
  end
end
