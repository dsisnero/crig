require "../../../../spec_helper"

# A scripted peer for the Responses websocket session (upstream
# `tests/common/websocket_script.rs`): the session's turn logic needs no socket,
# no TLS and no live server — a "peer" is a queue of frames, released one turn
# per write.
#
# The script is expressed in *turns*, which is how the protocol works: each
# `response.create` the session writes releases the next turn's server frames, so
# an assertion about what the server received reads `Script#sent`.
private alias Session = Crig::Providers::OpenAI::ResponsesWebSocketSession

private def scripted_model : Crig::Providers::OpenAI::ResponsesCompletionModel
  Crig::Providers::OpenAI::ResponsesCompletionModel.new(
    Crig::Providers::OpenAI::Client.new("test-key"),
    "gpt-4o",
  )
end

private def scripted_session(script : WebSocketScript::Script, event_timeout : Time::Span? = nil) : Session
  Session.from_connection(scripted_model, script.connection, event_timeout)
end

private def turn_frames(text : String) : Array(String)
  [
    %({"type":"response.created","sequence_number":0,"response":{"id":"resp_1","object":"response","created_at":0,"status":"in_progress","model":"gpt-4o","output":[]}}),
    %({"type":"response.output_text.delta","content_index":0,"delta":#{text.to_json},"item_id":"msg_1","output_index":0,"sequence_number":1}),
    %({"type":"response.completed","sequence_number":2,"response":{"id":"resp_1","object":"response","created_at":0,"status":"completed","model":"gpt-4o","output":[{"type":"message","id":"msg_1","role":"assistant","status":"completed","content":[{"type":"output_text","text":#{text.to_json}}]}]}}),
  ]
end

private def scripted_request : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(
    chat_history: [Crig::Completion::Message.user("hi")],
  )
end

describe WebSocketScript::Script do
  it "releases one turn's frames per write and records what was written" do
    script = WebSocketScript::Script.new([turn_frames("Web")])
    session = scripted_session(script)

    session.send(scripted_request)

    # The write is the cue: the scripted peer answers it with the turn.
    script.sent.size.should eq(1)
    JSON.parse(script.sent.first)["type"].as_s.should eq("response.create")

    session.next_event.kind.response?.should be_true
    session.next_event.kind.item?.should be_true

    completed = session.next_event
    completed.kind.response?.should be_true
    completed.response.not_nil!.response["id"].as_s.should eq("resp_1")
    completed.response.not_nil!.response["status"].as_s.should eq("completed")

    session.close
    script.closed?.should be_true
  end

  it "folds a scripted turn into a completion without a socket" do
    script = WebSocketScript::Script.new([turn_frames("Web")])
    session = scripted_session(script)

    response = session.completion(scripted_request)
    response.choice.first.text.not_nil!.text.should eq("Web")
  end

  it "ends the stream like a peer that hung up" do
    # One turn, then the peer closes: the session reads the turn and then the
    # close, which is a failure stating that it gave no reason.
    script = WebSocketScript::Script.turn([turn_frames("Web").first])
    session = scripted_session(script)
    session.send(scripted_request)

    session.next_event.kind.response?.should be_true
    error = expect_raises(Crig::ProviderError) { session.next_event }
    error.message.to_s.should contain("closed without a close reason")
  end

  # Upstream's `a_cancelled_read_does_not_lose_the_frame_off_runtime` guards a
  # read that is abandoned before its frame exists. Crystal has no future to drop,
  # so the port states the property at the boundary it does have: the peer channel
  # buffers a frame that arrives with no read pending, and the next read gets it
  # (a rendezvous channel would deadlock the peer inside `send`; an actor that
  # consumed the frame for an abandoned command would lose it).
  it "keeps a frame the peer sent while no read was pending" do
    delta = %({"type":"response.output_text.delta","content_index":0,"delta":"kept",) +
            %("item_id":"msg_1","logprobs":[],"output_index":0,"sequence_number":1})
    script = WebSocketScript::Script.turn([delta]).holding
    connection = script.connection
    session = Session.from_connection(scripted_model, connection)

    session.send(scripted_request)
    # The peer holds the turn, so the frame provably does not exist yet.
    connection.released?.should be_false
    connection.release
    connection.released?.should be_true

    # The frame arrived with no read pending; it is still there to be read.
    event = session.next_event
    event.kind.item?.should be_true
    chunk = event.item.not_nil!.data
    chunk.is_a?(Crig::Providers::OpenAI::OutputTextDelta).should be_true
    chunk.as(Crig::Providers::OpenAI::OutputTextDelta).chunk.delta.should eq("kept")
  end

  it "stalls instead of ending, so only the event timeout gets out" do
    # A server that accepted the turn and went quiet: the write succeeds and
    # nothing ever comes back.
    script = WebSocketScript::Script.new([] of Array(String)).stalling
    session = scripted_session(script, 50.milliseconds)
    session.send(scripted_request)

    error = expect_raises(Crig::ProviderError) { session.next_event }
    error.message.to_s.should contain("Timed out waiting for the next OpenAI websocket event")
  end
end

# ── turn-to-turn session semantics (upstream
# `tests/openai_responses_websocket.rs`) ────────────────────────────────────
#
# A session is a sequence of turns: each `response.create` chains to the last
# completed turn, and a terminal that arrives a second time belongs to the turn
# it already ended. These cells drive those rules through the same scripted
# peer, so the assertions are about the session's state and what it writes.
private def done_frame(response_id : String, status : String = "completed") : String
  %({"type":"response.done","response":{"id":#{response_id.to_json},"status":#{status.to_json}}})
end

private def failed_turn_frames(response_id : String) : Array(String)
  [
    %({"type":"response.failed","sequence_number":0,"response":{"id":#{response_id.to_json},) +
      %("object":"response","created_at":1,"status":"failed","model":"gpt-4o",) +
      %("error":{"code":"server_error","message":"boom"},"output":[],"tools":[]}}),
  ]
end

private def written_response_id(session : Session, script : WebSocketScript::Script) : JSON::Any?
  JSON.parse(script.sent.last)["previous_response_id"]?
end

describe "a Responses websocket session's turns" do
  it "refuses a send while a response is in flight" do
    script = WebSocketScript::Script.new([turn_frames("Web")])
    session = scripted_session(script)
    session.send(scripted_request)

    error = expect_raises(Crig::ProviderError) { session.send(scripted_request) }
    error.message.to_s.should contain("already in flight on this session")
  end

  it "refuses a send after the session closed" do
    session = scripted_session(WebSocketScript::Script.new([turn_frames("Web")]))
    session.close

    error = expect_raises(Crig::ProviderError) { session.send(scripted_request) }
    error.message.to_s.should contain("session is closed")
  end

  it "refuses a read before anything was sent" do
    session = scripted_session(WebSocketScript::Script.new([turn_frames("Web")]))

    error = expect_raises(Crig::ProviderError) { session.next_event }
    error.message.to_s.should contain("No OpenAI websocket response is currently in flight")
  end

  it "chains the next turn to the id a completed turn ended on" do
    script = WebSocketScript::Script.new([turn_frames("one"), turn_frames("two")])
    session = scripted_session(script)

    session.send(scripted_request)
    session.wait_for_completed_response["id"].as_s.should eq("resp_1")
    session.previous_response_id.should eq("resp_1")

    session.send(scripted_request)
    written_response_id(session, script).should eq(JSON::Any.new("resp_1"))
  end

  it "does not chain the next turn after a failed one" do
    script = WebSocketScript::Script.new([failed_turn_frames("resp_failed"), turn_frames("after")])
    session = scripted_session(script)

    session.send(scripted_request)
    expect_raises(Crig::ProviderError) { session.wait_for_completed_response }
    session.previous_response_id.should be_nil

    session.send(scripted_request)
    written_response_id(session, script).should be_nil
  end

  it "keeps a failed turn's late response.done out of the next request" do
    script = WebSocketScript::Script.new([
      failed_turn_frames("resp_failed"),
      [done_frame("resp_failed", "failed")] + turn_frames("after"),
    ])
    session = scripted_session(script)

    session.send(scripted_request)
    expect_raises(Crig::ProviderError) { session.wait_for_completed_response }

    session.send(scripted_request)
    # The late done is skipped, so the first event is the next turn's own.
    event = session.next_event
    event.kind.response?.should be_true
    event.response.not_nil!.kind.response_created?.should be_true
    written_response_id(session, script).should be_nil
  end

  it "ignores a late response.done for the turn that already ended" do
    script = WebSocketScript::Script.new([
      turn_frames("one"),
      [done_frame("resp_1")] + turn_frames("two"),
    ])
    session = scripted_session(script)

    session.send(scripted_request)
    session.wait_for_completed_response["id"].as_s.should eq("resp_1")

    session.send(scripted_request)
    event = session.next_event
    event.kind.response?.should be_true
    event.response.not_nil!.kind.response_created?.should be_true
  end

  it "keeps the late-done filter when the chain is cleared" do
    script = WebSocketScript::Script.new([
      turn_frames("one"),
      [done_frame("resp_1")] + turn_frames("two"),
    ])
    session = scripted_session(script)

    session.send(scripted_request)
    session.wait_for_completed_response
    session.clear_previous_response_id
    session.previous_response_id.should be_nil

    session.send(scripted_request)
    # The chain is gone from the request, but the late done is still skipped.
    written_response_id(session, script).should be_nil
    event = session.next_event
    event.response.not_nil!.kind.response_created?.should be_true
  end
end
