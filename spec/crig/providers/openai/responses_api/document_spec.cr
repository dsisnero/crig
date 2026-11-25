require "../../../../spec_helper"

# The Responses reply a stream of events adds up to (upstream
# `providers/openai/responses_api/streaming/document.rs` + its `document/tests.rs`,
# v0.44 #2680): what each lifecycle and item event adds to the rebuilt
# `Response`, and — unlike the interim record the decoder used to write — the
# whole object, so a streamed reply's `raw` is the body a unary call returns.
private alias ResponsesDocument = Crig::Providers::OpenAI::ResponsesDocument

private def responses_frame(event : JSON::Any) : Crig::HttpClient::WireFrame
  Crig::HttpClient::WireFrame.text(event.to_json)
end

private def responses_document(*events : JSON::Any) : JSON::Any
  document = ResponsesDocument.new
  events.each { |event| document.absorb(responses_frame(event)) }
  document.finish
end

private def responses_lifecycle(kind : String, response : JSON::Any) : JSON::Any
  JSON.parse(%({"type":"#{kind}","sequence_number":0,"response":#{response.to_json}}))
end

private def responses_item(kind : String, index : Int64, item : JSON::Any) : JSON::Any
  JSON.parse(
    %({"type":"#{kind}","sequence_number":1,"output_index":#{index},"item":#{item.to_json}}))
end

private def responses_message(id : String, text : String) : JSON::Any
  JSON.parse(
    %({"type":"message","id":"#{id}","role":"assistant","status":"completed",
       "content":[{"type":"output_text","text":"#{text}","annotations":[],"logprobs":[]}]}))
end

private def responses_call(id : String, arguments : String) : JSON::Any
  JSON.parse(
    %({"type":"function_call","id":"#{id}","call_id":"call_#{id}","name":"lookup",
       "arguments":#{arguments.to_json},"status":"completed"}))
end

private def responses_envelope(status : String, output : JSON::Any) : JSON::Any
  JSON.parse(
    %({"id":"resp_1","object":"response","model":"gpt-5.4","status":"#{status}",
       "output":#{output.to_json},
       "usage":{"input_tokens":9,"output_tokens":2,"total_tokens":11},
       "service_tier":"default"}))
end

private def responses_empty : JSON::Any
  JSON.parse("[]")
end

# The codex gateway's wire: it carries the contract, the path and the
# instructions, so a configuration builds the whole wire.
private def chatgpt_wire : Crig::Providers::OpenAI::Responses
  Crig::Providers::OpenAI::OpenAIConfig.with_key(
    Crig::Providers::OpenAI::Wire::Dialects::CHATGPT,
    "test-token",
  ).responses("gpt-5.4")
end

# One ChatGPT turn as the gateway streams it: the terminal states no output, so
# the done item is the reply's output.
private def chatgpt_turn_frames : Array(Crig::HttpClient::WireFrame)
  [
    %({"type":"response.created","sequence_number":0,"response":{"id":"resp_1","object":"response","created_at":1,"status":"in_progress","model":"gpt-5.4","output":[],"tools":[]}}),
    %({"type":"response.output_item.added","sequence_number":1,"output_index":0,"item":{"type":"function_call","id":"fc_1","call_id":"call_fc_1","name":"lookup","arguments":"","status":"in_progress"}}),
    %({"type":"response.function_call_arguments.delta","sequence_number":2,"output_index":0,"item_id":"fc_1","delta":"{\\"q\\":1}"}),
    %({"type":"response.output_item.done","sequence_number":3,"output_index":0,"item":{"type":"function_call","id":"fc_1","call_id":"call_fc_1","name":"lookup","arguments":"{\\"q\\":1}","status":"completed"}}),
    %({"type":"response.completed","sequence_number":4,"response":{"id":"resp_1","object":"response","created_at":1,"status":"completed","model":"gpt-5.4","usage":{"input_tokens":9,"output_tokens":2,"total_tokens":11},"output":[],"tools":[]}}),
    "[DONE]",
  ].map { |payload| Crig::HttpClient::WireFrame.text(payload) }
end

# The document one ChatGPT turn rebuilds: the terminal states no output, so the
# done item is the reply's output.
private def chatgpt_expected_document : JSON::Any
  JSON.parse(<<-JSON)
    {"id":"resp_1","object":"response","created_at":1,"status":"completed","model":"gpt-5.4",
     "usage":{"input_tokens":9,"output_tokens":2,"total_tokens":11},
     "output":[{"type":"function_call","id":"fc_1","call_id":"call_fc_1","name":"lookup","arguments":"{\\"q\\":1}","status":"completed"}],
     "tools":[]}
    JSON
end

# One ChatGPT turn as the gateway streams it, as its SSE body.
private def chatgpt_turn_body : String
  body = chatgpt_turn_frames.map { |frame| "data: #{frame.as_str}\n\n" }.join
  "#{body}"
end

describe Crig::Providers::OpenAI::ResponsesDocument do
  it "keeps a completed stream as its terminal response" do
    terminal = responses_envelope("completed", JSON.parse(%([#{responses_message("msg_1", "pong").to_json}])))
    document = responses_document(
      responses_lifecycle("response.created", responses_envelope("in_progress", responses_empty)),
      responses_item("response.output_item.added", 0_i64,
        JSON.parse(%({"type":"message","id":"msg_1","content":[]}))),
      JSON.parse(%({"type":"response.output_text.delta","output_index":0,"content_index":0,"delta":"pong","obfuscation":"x"})),
      responses_item("response.output_item.done", 0_i64, responses_message("msg_1", "pong")),
      responses_lifecycle("response.completed", terminal),
    )

    document.should eq(terminal)
  end

  # The ChatGPT backend's terminal states an empty `output`: the items the
  # stream finished take their places by output index, whatever order they
  # finished in.
  it "rebuilds an empty terminal output from the done items, by index" do
    reasoning = JSON.parse(
      %({"type":"reasoning","id":"rs_1","summary":[],"encrypted_content":"gAAA"}))
    document = responses_document(
      responses_lifecycle("response.created", responses_envelope("in_progress", responses_empty)),
      responses_item("response.output_item.added", 0_i64,
        JSON.parse(%({"type":"reasoning","id":"rs_1","summary":[]}))),
      responses_item("response.output_item.added", 1_i64,
        JSON.parse(%({"type":"function_call","id":"fc_1","arguments":""}))),
      responses_item("response.output_item.done", 1_i64, responses_call("fc_1", %({"q":1}))),
      responses_item("response.output_item.done", 0_i64, reasoning),
      responses_lifecycle("response.completed", responses_envelope("completed", responses_empty)),
    )

    document.should eq(
      responses_envelope("completed",
        JSON.parse(%([#{reasoning.to_json},#{responses_call("fc_1", %({"q":1})).to_json}]))))
  end

  it "keeps the output a terminal states" do
    terminal = responses_envelope("completed", JSON.parse(%([#{responses_message("msg_1", "final").to_json}])))
    document = responses_document(
      responses_item("response.output_item.done", 0_i64, responses_message("msg_1", "streamed")),
      responses_lifecycle("response.completed", terminal),
    )

    document.should eq(terminal)
  end

  it "is incomplete whatever the status its terminal body states" do
    terminal = responses_envelope("completed", JSON.parse(%([#{responses_message("msg_1", "po").to_json}])))
    terminal.as_h["incomplete_details"] = JSON.parse(%({"reason":"max_output_tokens"}))
    document = responses_document(responses_lifecycle("response.incomplete", terminal))

    rewritten = terminal.as_h.dup
    rewritten["status"] = JSON::Any.new("incomplete")
    document.should eq(JSON::Any.new(rewritten))
  end

  it "keeps a failed stream as its failed response" do
    failed = responses_envelope("failed", responses_empty)
    failed.as_h["error"] = JSON.parse(%({"code":"server_error","message":"boom"}))
    document = responses_document(
      responses_lifecycle("response.created", responses_envelope("in_progress", responses_empty)),
      responses_lifecycle("response.failed", failed),
    )

    document.should eq(failed)
  end

  # A stream cut before its terminal records the response so far, with the items
  # as last stated; a done item replaces the item it was added as.
  it "keeps a cut stream as the response so far" do
    added = JSON.parse(%({"type":"message","id":"msg_2","content":[]}))
    document = responses_document(
      responses_lifecycle("response.created", responses_envelope("queued", responses_empty)),
      responses_lifecycle("response.in_progress", responses_envelope("in_progress", responses_empty)),
      responses_item("response.output_item.added", 0_i64,
        JSON.parse(%({"type":"message","id":"msg_1","content":[]}))),
      responses_item("response.output_item.done", 0_i64, responses_message("msg_1", "pong")),
      responses_item("response.output_item.added", 0_i64,
        JSON.parse(%({"type":"message","id":"late"}))),
      responses_item("response.output_item.added", 1_i64, added),
    )

    document.should eq(
      responses_envelope("in_progress",
        JSON.parse(%([#{responses_message("msg_1", "pong").to_json},#{added.to_json}]))))
  end

  # A whole response body (a WebSocket `response.done`, or a unary body) is the
  # document, and nothing after a terminal replaces it.
  it "keeps a whole body as the document, and a terminal as final" do
    body = responses_envelope("completed", JSON.parse(%([#{responses_message("msg_1", "pong").to_json}])))
    responses_document(
      body,
      responses_lifecycle("response.in_progress", responses_envelope("in_progress", responses_empty)),
    ).should eq(body)

    terminal = responses_envelope("completed", JSON.parse(%([#{responses_message("msg_1", "pong").to_json}])))
    responses_document(
      responses_lifecycle("response.completed", terminal),
      responses_lifecycle("response.created", responses_envelope("in_progress", responses_empty)),
    ).should eq(terminal)
  end

  it "records nothing for a stream that states no response" do
    ResponsesDocument.new.finish.should eq(JSON.parse("null"))
    responses_document(
      JSON.parse(%({"type":"error","code":"rate_limit_exceeded","message":"slow down"}))).should eq(JSON.parse("null"))
    responses_document(
      JSON.parse(%({"type":"response.output_text.delta","output_index":0,"delta":"x"}))).should eq(JSON.parse("null"))
  end

  # Items with no response around them still rebuild a response.
  it "rebuilds a bare response from items with no lifecycle event" do
    responses_document(
      JSON.parse(%({"type":"response.output_item.done","item":#{responses_message("msg_1", "pong").to_json}})),
    ).should eq(
      JSON.parse(%({"object":"response","output":[#{responses_message("msg_1", "pong").to_json}]})))
  end

  # Copilot states its `copilot_usage` beside the terminal event's `response`;
  # the unary body states it at the top level.
  it "states fields beside a lifecycle response as fields of the document" do
    usage = JSON.parse(%({"total_nano_aiu":614775000}))
    terminal = responses_lifecycle(
      "response.completed",
      responses_envelope("completed", JSON.parse(%([#{responses_message("msg_1", "pong").to_json}]))),
    )
    terminal.as_h["copilot_usage"] = usage
    document = responses_document(
      responses_lifecycle("response.created", responses_envelope("in_progress", responses_empty)),
      terminal,
    )

    document["copilot_usage"].should eq(usage)
    document["sequence_number"]?.should be_nil
    document["type"]?.should be_nil
  end

  it "ignores a frame that is not a JSON object" do
    document = ResponsesDocument.new
    document.absorb(Crig::HttpClient::WireFrame.text("not json"))
    document.absorb(Crig::HttpClient::WireFrame.text("[1,2]"))
    document.finish.should eq(JSON.parse("null"))
  end

  # The upstream cell the raw-parity harness will finally carry
  # (`chatgpt_unary_and_streamed_replies_rebuild_one_output`): ChatGPT answers
  # even a unary request with an event stream whose terminal states no output,
  # so both paths rebuild the output from the items the stream finished, and
  # both record the same document.
  it "rebuilds one output for a ChatGPT turn on both paths" do
    frames = chatgpt_turn_frames
    request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("look it up").build

    unary = Crig::Driver::Model.new(chatgpt_wire, WireSpecStreamTransport.new(frames)).call(request)
    streamed_reply = Crig::Driver::Model.new(chatgpt_wire, WireSpecStreamTransport.new(frames)).stream(request)
    streamed = begin
      while streamed_reply.next_item
      end
      streamed_reply.finish
    end

    streamed.raw_response.should eq(unary.raw_response)
    streamed.raw_response.should eq(chatgpt_expected_document)
  end

  # The wire names it, and a streamed reply records it as the reply's `raw`: the
  # ChatGPT backend's terminal states no output, so the reply's document is the
  # terminal response with the output the stream's items state.
  it "is the raw document of a streamed reply through the wire" do
    body = chatgpt_turn_body

    server = LocalSpecServer.start do |context|
      context.response.content_type = "text/event-stream"
      context.response.print(body)
    end
    server = server || raise "the loopback server could not bind"
    begin
      client = Crig::Providers::ChatGPT::Client.new("test-token", nil, server.base_url)
      response = client.completion_model(Crig::Providers::ChatGPT::GPT_5_4).completion(
        Crig::Completion::Request::CompletionRequestBuilder.from_prompt("look it up").build)

      # The terminal states no output; the done item is the output, so the raw
      # document is the terminal response with the call in it.
      response.raw_response.should eq(chatgpt_expected_document)
      response.choice.first.tool_call.try(&.function.name).should eq("lookup")
    ensure
      server.close
    end
  end
end
