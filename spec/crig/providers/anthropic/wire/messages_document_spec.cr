require "../../../../spec_helper"

# The `Message` a streamed Messages reply adds up to (upstream
# `providers/anthropic/streaming/document.rs`): a streamed reply's `raw` is the
# body a unary reply is, so one reading of `raw` serves both — and every
# Messages dialect shares the reassembler.
#
# Built here, not recorded: the recorded pairs cover text, thinking, tool use
# and a stop sequence; no recording streams citations, server tools, a
# `fallback` block, a container, a gateway's partial events, a failed or cut
# reply, or any Messages dialect.
private alias MessagesDocument = Crig::Providers::Anthropic::Wire::MessagesDocument

private def anthropic_frame(event : JSON::Any) : Crig::HttpClient::WireFrame
  Crig::HttpClient::WireFrame.text(event.to_json)
end

private def anthropic_rebuilt(events : Array(JSON::Any)) : JSON::Any
  document = MessagesDocument.new
  events.each { |event| document.absorb(anthropic_frame(event)) }
  document.finish
end

private def anthropic_start(index : Int64, content_block : JSON::Any) : JSON::Any
  JSON.parse(
    %({"type":"content_block_start","index":#{index},"content_block":#{content_block.to_json}}))
end

private def anthropic_delta(index : Int64, delta : JSON::Any) : JSON::Any
  JSON.parse(%({"type":"content_block_delta","index":#{index},"delta":#{delta.to_json}}))
end

private def anthropic_stop(index : Int64) : JSON::Any
  JSON.parse(%({"type":"content_block_stop","index":#{index}}))
end

private def anthropic_message_start(model : String, usage : JSON::Any) : JSON::Any
  JSON.parse(<<-JSON)
    {"type":"message_start","message":{"id":"msg_1","type":"message","role":"assistant",
     "model":"#{model}","content":[],"stop_reason":null,"stop_sequence":null,
     "usage":#{usage.to_json}}}
    JSON
end

# A turn that thinks, answers with a citation and calls a tool, streamed.
private def anthropic_thinking_text_and_call(model : String) : Array(JSON::Any)
  citation = JSON.parse(<<-JSON)
    {"type":"char_location","cited_text":"Paris","document_index":0,
     "start_char_index":0,"end_char_index":5}
    JSON
  [
    anthropic_message_start(model, JSON.parse(
      %({"input_tokens":20,"output_tokens":1,"cache_creation_input_tokens":0,
         "cache_read_input_tokens":0,"service_tier":"standard"}))),
    anthropic_start(0, JSON.parse(%({"type":"thinking","thinking":"","signature":""}))),
    JSON.parse(%({"type":"ping"})),
    anthropic_delta(0, JSON.parse(%({"type":"thinking_delta","thinking":"Let me "}))),
    anthropic_delta(0, JSON.parse(%({"type":"thinking_delta","thinking":"think."}))),
    anthropic_delta(0, JSON.parse(%({"type":"signature_delta","signature":"sig"}))),
    anthropic_stop(0),
    anthropic_start(1, JSON.parse(%({"type":"text","text":""}))),
    anthropic_delta(1, JSON.parse(%({"type":"text_delta","text":"Paris"}))),
    anthropic_delta(1, JSON.parse(%({"type":"citations_delta","citation":#{citation.to_json}}))),
    anthropic_delta(1, JSON.parse(%({"type":"text_delta","text":" it is."}))),
    anthropic_stop(1),
    anthropic_start(2, JSON.parse(
      %({"type":"tool_use","id":"toolu_1","name":"lookup","input":{}}))),
    anthropic_delta(2, JSON.parse(%({"type":"input_json_delta","partial_json":""}))),
    anthropic_delta(2, JSON.parse(%({"type":"input_json_delta","partial_json":"{\\"q\\": "}))),
    anthropic_delta(2, JSON.parse(%({"type":"input_json_delta","partial_json":"\\"x\\"}"}))),
    anthropic_stop(2),
    JSON.parse(
      %({"type":"message_delta","delta":{"stop_reason":"tool_use","stop_sequence":null},
         "usage":{"output_tokens":42}})),
    JSON.parse(%({"type":"message_stop"})),
  ]
end

# The unary body of the turn `anthropic_thinking_text_and_call` streams.
private def anthropic_thinking_text_and_call_unary(model : String) : JSON::Any
  JSON.parse(<<-JSON)
    {"id":"msg_1","type":"message","role":"assistant","model":"#{model}",
     "content":[
       {"type":"thinking","thinking":"Let me think.","signature":"sig"},
       {"type":"text","text":"Paris it is.","citations":[
         {"type":"char_location","cited_text":"Paris","document_index":0,
          "start_char_index":0,"end_char_index":5}]},
       {"type":"tool_use","id":"toolu_1","name":"lookup","input":{"q":"x"}}],
     "stop_reason":"tool_use","stop_sequence":null,
     "usage":{"input_tokens":20,"output_tokens":42,"cache_creation_input_tokens":0,
              "cache_read_input_tokens":0,"service_tier":"standard"}}
    JSON
end

# A leading `fallback`, a server tool call with its streamed input, the server
# tool's result, a cited answer, the container and the usage the stream ends
# with.
private def anthropic_server_tools : Array(JSON::Any)
  location = JSON.parse(<<-JSON)
    {"type":"web_search_result_location","url":"https://www.rust-lang.org",
     "title":"Rust","encrypted_index":"idx","cited_text":"Rust"}
    JSON
  [
    anthropic_message_start("claude-opus-5-5", JSON.parse(
      %({"input_tokens":5,"output_tokens":1,"service_tier":"standard",
         "cache_creation":{"ephemeral_5m_input_tokens":2,"ephemeral_1h_input_tokens":0}}))),
    anthropic_start(0, JSON.parse(
      %({"type":"fallback","from":{"model":"claude-opus-5-5"},
         "to":{"model":"claude-opus-4-8"}}))),
    anthropic_stop(0),
    anthropic_start(1, JSON.parse(
      %({"type":"server_tool_use","id":"srvtoolu_1","name":"web_search","input":{}}))),
    anthropic_delta(1, JSON.parse(
      %({"type":"input_json_delta","partial_json":"{\\"query\\": \\"rust\\"}"}))),
    anthropic_stop(1),
    anthropic_start(2, JSON.parse(<<-JSON)),
      {"type":"web_search_tool_result","tool_use_id":"srvtoolu_1","content":[
        {"type":"web_search_result","url":"https://www.rust-lang.org",
         "title":"Rust","encrypted_content":"enc"}]}
      JSON
    anthropic_stop(2),
    anthropic_start(3, JSON.parse(%({"type":"text","text":""}))),
    anthropic_delta(3, JSON.parse(%({"type":"citations_delta","citation":#{location.to_json}}))),
    anthropic_delta(3, JSON.parse(%({"type":"text_delta","text":"Rust."}))),
    anthropic_stop(3),
    JSON.parse(<<-JSON),
      {"type":"message_delta",
       "delta":{"stop_reason":"end_turn","stop_sequence":null,"stop_details":null,
                "container":{"id":"cont_1","expires_at":"2026-10-06T00:00:00Z"}},
       "usage":{"output_tokens":9,"speed":"fast",
                "server_tool_use":{"web_search_requests":1}}}
      JSON
    JSON.parse(%({"type":"message_stop"})),
  ]
end

private def anthropic_server_tools_unary : JSON::Any
  JSON.parse(<<-JSON)
    {"id":"msg_1","type":"message","role":"assistant","model":"claude-opus-5-5",
     "content":[
       {"type":"fallback","from":{"model":"claude-opus-5-5"},
        "to":{"model":"claude-opus-4-8"}},
       {"type":"server_tool_use","id":"srvtoolu_1","name":"web_search",
        "input":{"query":"rust"}},
       {"type":"web_search_tool_result","tool_use_id":"srvtoolu_1","content":[
         {"type":"web_search_result","url":"https://www.rust-lang.org",
          "title":"Rust","encrypted_content":"enc"}]},
       {"type":"text","text":"Rust.","citations":[
         {"type":"web_search_result_location","url":"https://www.rust-lang.org",
          "title":"Rust","encrypted_index":"idx","cited_text":"Rust"}]}],
     "stop_reason":"end_turn","stop_sequence":null,"stop_details":null,
     "container":{"id":"cont_1","expires_at":"2026-10-06T00:00:00Z"},
     "usage":{"input_tokens":5,"output_tokens":9,"service_tier":"standard",
              "cache_creation":{"ephemeral_5m_input_tokens":2,"ephemeral_1h_input_tokens":0},
              "speed":"fast","server_tool_use":{"web_search_requests":1}}}
    JSON
end

# The reply `wire` folds from `frames`, its `raw` the reassembler's.
private def anthropic_reply(wire, frames : Array(JSON::Any)) : Crig::Completion::CompletionResponse(JSON::Any)
  transport = WireSpecStreamTransport.new(frames.map { |event| anthropic_frame(event) })
  Crig::Driver::Model.new(wire, transport).call(
    Crig::Completion::Request::CompletionRequest.new(
      chat_history: [Crig::Completion::Message.user("hi")]))
end

private def anthropic_streamed(wire, frames : Array(JSON::Any)) : Crig::Completion::CompletionResponse(JSON::Any)
  transport = WireSpecStreamTransport.new(frames.map { |event| anthropic_frame(event) })
  stream = Crig::Driver::Model.new(wire, transport).stream(
    Crig::Completion::Request::CompletionRequest.new(
      chat_history: [Crig::Completion::Message.user("hi")]))
  while stream.next_item
  end
  stream.finish
end

describe Crig::Providers::Anthropic::Wire::MessagesDocument do
  it "rebuilds the unary message a stream states" do
    model = "claude-sonnet-4-6"

    anthropic_rebuilt(anthropic_thinking_text_and_call(model))
      .should eq(anthropic_thinking_text_and_call_unary(model))
  end

  # Every Messages dialect shares the reassembler, so a stream's `raw` on each
  # is its unary document.
  it "streams the unary document on every Messages dialect" do
    dialects = [
      {Crig::Providers::Anthropic::Wire::Dialects::ANTHROPIC, "claude-sonnet-4-6"},
      {Crig::Providers::Anthropic::Wire::Dialects::ZAI, "glm-5"},
      {Crig::Providers::Anthropic::Wire::Dialects::MINIMAX, "MiniMax-M2.7"},
      {Crig::Providers::Anthropic::Wire::Dialects::MOONSHOT, "kimi-k3"},
      {Crig::Providers::Anthropic::Wire::Dialects::XIAOMIMIMO, "mimo-v2.5"},
    ]
    dialects.each do |(dialect, model)|
      wire = Crig::Providers::Anthropic::AnthropicConfig.with_key(dialect, "sk-test").completion(model)
      unary = anthropic_reply(wire, [anthropic_thinking_text_and_call_unary(model)])
      streamed = anthropic_streamed(wire, anthropic_thinking_text_and_call(model))

      streamed.raw_response.should eq(unary.raw_response)
      streamed.raw_response.should eq(anthropic_thinking_text_and_call_unary(model))
    end
  end

  # Server-tool blocks and a `fallback` arrive whole and are kept, and every
  # field the Anthropic extras read is read the same from both replies' `raw`.
  it "keeps a server tool, a fallback block and the container, and the extras read alike" do
    streamed = anthropic_rebuilt(anthropic_server_tools)
    unary = anthropic_server_tools_unary
    streamed.should eq(unary)

    extras = ->(raw : JSON::Any) do
      Crig::Providers::Anthropic::AnthropicExtras.from_reply("anthropic.messages", raw)
    end
    from_stream = extras.call(streamed)
    from_stream.should eq(extras.call(unary))
    from_stream.fallback_model.should eq("claude-opus-4-8")
    from_stream.speed.should eq("fast")
    from_stream.stop_reason.should eq("end_turn")
    from_stream.container.try(&.id).should eq("cont_1")
    from_stream.server_tool_use.try(&.web_search_requests).should eq(1)
    from_stream.cache_creation.try(&.ephemeral_5m_input_tokens).should eq(2)
  end

  # `message_delta`'s counters fold over `message_start`'s: a `null` does not
  # erase a count, and a zero input count (a gateway leaving it out) does not
  # erase the started one.
  it "folds the terminal usage over the start usage" do
    split = JSON.parse(%({"ephemeral_1h_input_tokens":3,"ephemeral_5m_input_tokens":1}))
    document = anthropic_rebuilt([
      anthropic_message_start("claude-sonnet-4-6", JSON.parse(
        %({"input_tokens":10,"output_tokens":0,"cache_creation_input_tokens":4,
           "cache_read_input_tokens":6,"cache_creation":#{split.to_json}}))),
      JSON.parse(
        %({"type":"message_delta","delta":{"stop_reason":"end_turn"},
           "usage":{"input_tokens":0,"output_tokens":3,"cache_read_input_tokens":null}})),
    ])

    document["usage"].should eq(JSON.parse(<<-JSON))
      {"input_tokens":10,"output_tokens":3,"cache_creation_input_tokens":4,
       "cache_read_input_tokens":6,"cache_creation":#{split.to_json}}
      JSON
    document["stop_reason"].as_s.should eq("end_turn")
  end

  # A reply that fails in band, or is cut short, keeps the message so far; a
  # call cut short keeps its streamed input only when it parses.
  it "keeps the message so far when the reply failed or was cut short" do
    opened = [
      anthropic_message_start("claude-sonnet-4-6", JSON.parse(%({"input_tokens":3,"output_tokens":0}))),
      anthropic_start(0, JSON.parse(%({"type":"text","text":""}))),
      anthropic_delta(0, JSON.parse(%({"type":"text_delta","text":"Par"}))),
    ]
    document = anthropic_rebuilt(
      opened + [JSON.parse(%({"type":"error","error":{"type":"overloaded_error","message":"busy"}}))])
    document["content"].should eq(JSON.parse(%([{"type":"text","text":"Par"}])))
    document["stop_reason"].raw.should be_nil
    document["error"]?.should be_nil

    call = ->(input : String) do
      anthropic_rebuilt([
        anthropic_message_start("claude-sonnet-4-6", JSON.parse(%({"input_tokens":3,"output_tokens":0}))),
        anthropic_start(0, JSON.parse(
          %({"type":"tool_use","id":"toolu_1","name":"lookup","input":{}}))),
        anthropic_delta(0, JSON.parse(
          %({"type":"input_json_delta","partial_json":#{input.to_json}}))),
      ])
    end
    call.call(%({"q": "x"}))["content"][0]["input"].should eq(JSON.parse(%({"q":"x"})))
    # Input that does not parse leaves the input the block opened with.
    call.call("{\"q\": ")["content"][0]["input"].should eq(JSON.parse("{}"))

    MessagesDocument.new.finish.should eq(JSON.parse("null"))
    anthropic_rebuilt([JSON.parse(%({"type":"ping"}))]).should eq(JSON.parse("null"))
  end

  # A whole `message` frame is the document as sent.
  it "keeps a whole message frame as the document" do
    whole = anthropic_thinking_text_and_call_unary("claude-sonnet-4-6")
    whole.as_h["unknown_field"] = JSON::Any.new(true)

    anthropic_rebuilt([whole]).should eq(whole)
  end

  # A gateway that skips `content_block_start` and `message_start` still
  # rebuilds the text it streamed, as the decoder reads it.
  it "rebuilds the text a gateway streams without block starts" do
    document = anthropic_rebuilt([
      anthropic_delta(0, JSON.parse(%({"type":"thinking_delta","thinking":"hm"}))),
      anthropic_delta(1, JSON.parse(%({"type":"text_delta","text":"hi"}))),
      JSON.parse(
        %({"type":"message_delta","delta":{"stop_reason":"end_turn"},
           "usage":{"output_tokens":1}})),
    ])

    document.should eq(JSON.parse(<<-JSON))
      {"content":[{"type":"thinking","thinking":"hm"},{"type":"text","text":"hi"}],
       "stop_reason":"end_turn","usage":{"output_tokens":1}}
      JSON
  end
end
