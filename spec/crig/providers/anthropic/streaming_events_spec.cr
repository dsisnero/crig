require "../../../spec_helper"

module Crig::Providers::Anthropic
  describe StreamingEvent do
    it "treats a null message start body as a known no-op" do
      event = StreamingEvent.from_json_value(JSON.parse(%({"type":"message_start","message":null})))

      event.kind.message_start?.should be_true
      event.message.should be_nil
    end

    it "models top-level provider error envelopes" do
      event = StreamingEvent.from_json_value(JSON.parse(%({"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}})))

      event.kind.error?.should be_true
      event.error.not_nil!["type"].as_s.should eq("overloaded_error")
      event.error.not_nil!["message"].as_s.should eq("Overloaded")
    end

    it "rejects malformed known content deltas" do
      expect_raises(KeyError) do
        StreamingEvent.from_json_value(JSON.parse(%({"type":"content_block_delta","index":0,"delta":{"text":"hello"}})))
      end
      expect_raises(TypeCastError) do
        StreamingEvent.from_json_value(JSON.parse(%({"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":42}})))
      end
    end

    it "treats a novel nested delta type as a no-op" do
      event = StreamingEvent.from_json_value(JSON.parse(%({"type":"content_block_delta","index":0,"delta":{"type":"banana_delta","x":1}})))

      event.delta.not_nil!.kind.unknown?.should be_true
      choice, _, _ = Anthropic.handle_event(event, nil, nil)
      choice.should be_nil
    end

    it "preserves citation delta metadata as text additional params" do
      event = StreamingEvent.from_json_value(JSON.parse(%({
        "type":"content_block_delta",
        "index":0,
        "delta":{"type":"citations_delta","citation":{
          "type":"char_location",
          "cited_text":"The grass is green.",
          "document_index":0,
          "document_title":"Example",
          "start_char_index":0,
          "end_char_index":20
        }}
      })))

      choice, _, _ = Anthropic.handle_event(event, nil, nil)

      choice.not_nil!.kind.text_additional_params?.should be_true
      citation = choice.not_nil!.additional_params.not_nil!["citations"].as_a.first
      citation["type"].as_s.should eq("char_location")
      citation["document_title"].as_s.should eq("Example")
    end

    it "preserves search and web-search citation delta metadata" do
      search = StreamingEvent.from_json_value(JSON.parse(%({"type":"content_block_delta","index":0,"delta":{"type":"citations_delta","citation":{"type":"search_result_location","cited_text":"API requests require a key.","source":"https://docs.example.com/api-reference","title":"API Reference","search_result_index":0,"start_block_index":0,"end_block_index":1}}})))
      web = StreamingEvent.from_json_value(JSON.parse(%({"type":"content_block_delta","index":0,"delta":{"type":"citations_delta","citation":{"type":"web_search_result_location","cited_text":"Claude Shannon was a mathematician.","url":"https://example.com/shannon","title":null,"encrypted_index":"encrypted-reference"}}})))

      search.delta.not_nil!.citation.not_nil!.kind.search_result_location?.should be_true
      web.delta.not_nil!.citation.not_nil!.kind.web_search_result_location?.should be_true
      web.delta.not_nil!.citation.not_nil!.raw["title"].raw.should be_nil
    end

    it "preserves code execution tool results as raw text metadata" do
      event = StreamingEvent.from_json_value(JSON.parse(%({
        "type":"content_block_start",
        "index":1,
        "content_block":{
          "type":"code_execution_tool_result",
          "tool_use_id":"srvtoolu_01",
          "content":{
            "type":"code_execution_result",
            "return_code":0,
            "stdout":"42\\n",
            "stderr":"",
            "content":[]
          }
        }
      })))

      choice, _, _ = Anthropic.handle_event(event, nil, nil)

      choice.not_nil!.kind.text_start?.should be_true
      raw = choice.not_nil!.additional_params.not_nil![ANTHROPIC_RAW_CONTENT_KEY]
      raw["type"].as_s.should eq("code_execution_tool_result")
      raw["content"]["stdout"].as_s.should eq("42\n")
    end

    it "opens text blocks as text starts" do
      choice, _, _ = Anthropic.handle_event(
        StreamingEvent.new(
          StreamingEventKind::ContentBlockStart,
          content_block: Content.text(""),
        ),
        nil,
        nil,
      )

      choice.not_nil!.kind.text_start?.should be_true
    end

    it "preserves web search result blocks as raw text metadata" do
      event = StreamingEvent.from_json_value(JSON.parse(%({
        "type":"content_block_start",
        "index":2,
        "content_block":{
          "type":"web_search_tool_result",
          "tool_use_id":"srvtoolu_01",
          "content":[{"type":"web_search_result","url":"https://example.com/shannon","title":"Claude Shannon","encrypted_content":"encrypted-content"}]
        }
      })))

      choice, _, _ = Anthropic.handle_event(event, nil, nil)

      choice.not_nil!.kind.text_start?.should be_true
      raw = choice.not_nil!.additional_params.not_nil![ANTHROPIC_RAW_CONTENT_KEY]
      raw["content"].as_a.first["encrypted_content"].as_s.should eq("encrypted-content")
    end

    it "accumulates server tool input as provider-owned raw metadata" do
      start = StreamingEvent.from_json_value(JSON.parse(%({"type":"content_block_start","index":0,"content_block":{"type":"server_tool_use","id":"srvtoolu_01","name":"web_search","input":null}})))
      choice, tool_state, thinking_state = Anthropic.handle_event(start, nil, nil)
      choice.should be_nil

      delta = StreamingEvent.from_json_value(JSON.parse(%({"type":"content_block_delta","index":0,"delta":{"type":"input_json_delta","partial_json":"{\\"query\\":\\"claude shannon birth date\\"}"}})))
      choice, tool_state, thinking_state = Anthropic.handle_event(delta, tool_state, thinking_state)
      choice.should be_nil

      choice, _, _ = Anthropic.handle_event(StreamingEvent.new(StreamingEventKind::ContentBlockStop), tool_state, thinking_state)
      raw = choice.not_nil!.additional_params.not_nil![ANTHROPIC_RAW_CONTENT_KEY]
      raw["type"].as_s.should eq("server_tool_use")
      raw["input"]["query"].as_s.should eq("claude shannon birth date")
    end

    it "preserves a thinking signature delivered on content block start" do
      start = StreamingEvent.new(
        StreamingEventKind::ContentBlockStart,
        content_block: Content.thinking("", "up_front_signature"),
      )
      _, _, thinking_state = Anthropic.handle_event(start, nil, nil)

      choice, _, _ = Anthropic.handle_event(
        StreamingEvent.new(StreamingEventKind::ContentBlockStop),
        nil,
        thinking_state,
      )

      choice.not_nil!.reasoning_content.not_nil!.signature.should eq("up_front_signature")
    end

    it "uses signature deltas instead of concatenating them with the opening signature" do
      start = StreamingEvent.new(
        StreamingEventKind::ContentBlockStart,
        content_block: Content.thinking("reasoning", "opening"),
      )
      _, _, thinking_state = Anthropic.handle_event(start, nil, nil)

      _, _, thinking_state = Anthropic.handle_event(
        StreamingEvent.new(
          StreamingEventKind::ContentBlockDelta,
          delta: ContentDelta.new(ContentDeltaKind::SignatureDelta, signature: "delta_"),
        ),
        nil,
        thinking_state,
      )
      _, _, thinking_state = Anthropic.handle_event(
        StreamingEvent.new(
          StreamingEventKind::ContentBlockDelta,
          delta: ContentDelta.new(ContentDeltaKind::SignatureDelta, signature: "assembled"),
        ),
        nil,
        thinking_state,
      )
      choice, _, _ = Anthropic.handle_event(
        StreamingEvent.new(StreamingEventKind::ContentBlockStop),
        nil,
        thinking_state,
      )

      choice.not_nil!.reasoning_content.not_nil!.signature.should eq("delta_assembled")
    end

    it "streams opening thinking text as the first reasoning delta" do
      choice, _, thinking_state = Anthropic.handle_event(
        StreamingEvent.new(
          StreamingEventKind::ContentBlockStart,
          content_block: Content.thinking("opening "),
        ),
        nil,
        nil,
      )

      choice.not_nil!.kind.reasoning_delta?.should be_true
      choice.not_nil!.reasoning_delta.should eq("opening ")
      thinking_state.not_nil!.thinking.should eq("opening ")
    end
  end
end
