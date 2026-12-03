require "./support/anthropic_native"

describe "native Anthropic citation and hosted-content originals" do
  it "retains each original wire fixture through native decode and stored history" do
    [
      JSON.parse(%({"type":"text","text":"hello","citations":[{"type":"char_location","cited_text":"hello","document_index":0,"start_char_index":5,"end_char_index":10}]})),
      JSON.parse(%({"type":"text","text":"hello","citations":[{"type":"page_location","cited_text":"hello","document_index":0,"start_page_number":1,"end_page_number":2}]})),
      JSON.parse(%({"type":"text","text":"hello","citations":[{"type":"content_block_location","cited_text":"hello","document_index":0,"start_block_index":0,"end_block_index":1}]})),
      JSON.parse(%({"type":"text","text":"API keys are required.","citations":[{"type":"search_result_location","cited_text":"All API requests must include an API key.","source":"https://docs.example.com/api-reference","title":"API Reference","search_result_index":0,"start_block_index":0,"end_block_index":1}]})),
      JSON.parse(%({"type":"text","text":"Claude Shannon worked at Bell Labs.","citations":[{"type":"web_search_result_location","cited_text":"Claude Shannon was a mathematician.","url":"https://example.com/shannon","title":"Claude Shannon","encrypted_index":"encrypted-reference"}]})),
      JSON.parse(%({"type":"text","text":"Claude Shannon worked at Bell Labs.","citations":[{"type":"web_search_result_location","cited_text":"Claude Shannon was a mathematician.","url":"https://example.com/shannon","title":null,"encrypted_index":"encrypted-reference"}]})),
      JSON.parse(%({"type":"text","text":"hello","citations":[{"type":"future_citation_kind","foo":"bar"}]})),
      JSON.parse(%({"type":"text","text":"cited text","citations":[{"type":"char_location","cited_text":"cited","document_index":0,"start_char_index":0,"end_char_index":5}]})),
      JSON.parse(%({"type":"text","text":"plain text"})),
      JSON.parse(%({"type":"server_tool_use","id":"toolu_01","name":"web_search","input":{}})),
      JSON.parse(%({"type":"web_search_tool_result","tool_use_id":"toolu_01","content":["Result 1","Result 2"]})),
    ].each do |item|
      response = AnthropicNative.decode([item])
      response.choice.size.should eq(1)
      block = response.choice.first
      raw = block.opaque.try(&.item) || block.native_item
      raw.should eq(item)
      restored = Crig::Completion::Message.from_json(response.message.not_nil!.to_json)
      restored.assistant_turn.not_nil!.content.first.should eq(block)
      if item["type"].as_s == "text"
        block.text.not_nil!.text.should eq(item["text"].as_s)
      end
    end
  end
end
