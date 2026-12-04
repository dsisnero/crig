require "../../../support/anthropic_native"

private alias NSE = MessagesNativeHistory

describe "native Messages streaming originals" do
  it "accepts a null start but refuses a delta for an unopened item" do
    frames = JSON.parse(%([{"type":"message_start","message":null},{"type":"content_block_delta","index":0,"delta":{"type":"banana_delta","x":1}},{"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":{"output_tokens":0}}])).as_a
    expect_raises(Crig::ProviderError, /not open/) { NSE.decode(frames) }
  end

  it "keeps top-level provider error envelopes" do
    frame = JSON.parse(%({"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}))
    error = expect_raises(Crig::ProviderError) { NSE.decode([frame]) }
    error.provider_response_body.should eq(frame.to_json)
  end

  it "refuses a known delta with a non-string text" do
    frame = JSON.parse(%({"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":42}}))
    expect_raises(Crig::ProviderError, /carries no string/) { NSE.decode([frame]) }
  end

  it "retains char, search and web citation deltas as native and canonical citations" do
    citations = JSON.parse(%([{"type":"char_location","cited_text":"The grass is green.","document_index":0,"document_title":"Example","start_char_index":0,"end_char_index":20},{"type":"search_result_location","cited_text":"API requests require a key.","source":"https://docs.example.com/api-reference","title":"API Reference","search_result_index":0,"start_block_index":0,"end_block_index":1},{"type":"web_search_result_location","cited_text":"Claude Shannon was a mathematician.","url":"https://example.com/shannon","title":null,"encrypted_index":"encrypted-reference"}])).as_a
    citations.each do |citation|
      deltas = [JSON.parse({"type" => "citations_delta", "citation" => citation}.to_json)]
      response = NSE.decode(NSE.reply([NSE.block(0, JSON.parse(%({"type":"text","text":"Claim"})), deltas)]))
      response.choice.first.text.not_nil!.citations.size.should eq(1)
      response.choice.first.native_item.not_nil!["citations"].should eq(JSON::Any.new([citation]))
    end
  end

  it "keeps code execution and web results as opaque blocks rather than text sidecars" do
    JSON.parse(%([{"type":"code_execution_tool_result","tool_use_id":"srvtoolu_01","content":{"type":"code_execution_result","return_code":0,"stdout":"42","stderr":"","content":[]}},{"type":"web_search_tool_result","tool_use_id":"srvtoolu_01","content":[{"type":"web_search_result","url":"https://example.com/shannon","title":"Claude Shannon","encrypted_content":"encrypted-content"}]}])).as_a.each do |item|
      response = NSE.decode(NSE.reply([NSE.block(2, item)]))
      response.choice.first.opaque.not_nil!.item.should eq(item)
    end
  end

  it "accumulates hosted input in the provider-owned item" do
    item = JSON.parse(%({"type":"server_tool_use","id":"srvtoolu_01","name":"web_search","input":null}))
    delta = JSON.parse({"type" => "input_json_delta", "partial_json" => %({"query":"claude shannon birth date"})}.to_json)
    response = NSE.decode(NSE.reply([NSE.block(0, item, [delta])]))
    raw = response.choice.first.opaque.not_nil!.item
    raw["type"].as_s.should eq("server_tool_use")
    raw["input"]["query"].as_s.should eq("claude shannon birth date")
  end

  it "keeps the opening signature and appends all signature fragments" do
    item = JSON.parse(%({"type":"thinking","thinking":"reasoning","signature":"opening"}))
    deltas = JSON.parse(%([{"type":"signature_delta","signature":"delta_"},{"type":"signature_delta","signature":"assembled"}])).as_a
    response = NSE.decode(NSE.reply([NSE.block(0, item, deltas)]))
    response.choice.first.native_item.not_nil!["signature"].as_s.should eq("openingdelta_assembled")
    response.choice.first.reasoning.not_nil!.text.should eq("reasoning")
  end

  it "keeps an up-front signature and opening thinking text" do
    item = JSON.parse(%({"type":"thinking","thinking":"opening ","signature":"up_front_signature"}))
    response = NSE.decode(NSE.reply([NSE.block(0, item)]))
    response.choice.first.native_item.should eq(item)
    response.choice.first.reasoning.not_nil!.text.should eq("opening ")
  end

  it "assembles interleaved thinking and tool input by content index" do
    thinking = NSE.block(0, JSON.parse(%({"type":"thinking","thinking":"","signature":""})), JSON.parse(%([{"type":"thinking_delta","thinking":"Analyzing the request..."},{"type":"signature_delta","signature":"test_signature"}])).as_a)
    fragments = [%({"location":), %("Paris",), %("temp":"20C"})].map { |text| JSON.parse({"type" => "input_json_delta", "partial_json" => text}.to_json) }
    call = NSE.block(1, JSON.parse(%({"type":"tool_use","id":"tool_123","name":"test_tool","input":{}})), fragments)
    response = NSE.decode(NSE.reply([thinking, call], "tool_use"))
    response.choice[0].reasoning.not_nil!.text.should eq("Analyzing the request...")
    response.choice[0].native_item.not_nil!["signature"].as_s.should eq("test_signature")
    tool = response.choice[1].tool_call.not_nil!
    tool.id.wire.should eq("tool_123")
    tool.function.name.should eq("test_tool")
    tool.function.arguments.should eq(JSON.parse(%({"location":"Paris","temp":"20C"})))
  end
end
