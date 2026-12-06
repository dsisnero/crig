require "../../../../../spec_helper"

# Ported from `providers/openai/responses_api/streaming/tests.rs` (pinned
# v0.44.0): the Responses stream's statuses, replay identities and restatement
# agreement. The harness restates any whole reply as the stream a provider would
# send for it, so a cell can compare the two folds.
private alias SC = ResponsesStreamingCorpus

private def sc_json(text : String) : JSON::Any
  JSON.parse(text)
end

describe "the Responses stream's statuses (pinned streaming/tests.rs)" do
  # A whole reply and its restatement as a stream fold into the same turn.
  it "agrees with a whole reply's restatement as a stream" do
    replies = [
      SC.every_kind,
      [SC.message("msg_1", "Just text.")],
      [
        SC.reasoning("rs_1", [] of String),
        SC.function_call("fc_1", "call_1", ""),
        SC.function_call("fc_2", "call_2", %({"nested":{"deep":[1,2]}})),
      ],
    ]
    replies.each do |output|
      unary = SC.whole(output)
      streamed = SC.stream(SC.restated(output))
      SC.numbered(streamed.message).should eq(SC.numbered(unary.message))
    end
  end

  # An incomplete turn reports why, unless the output limit cut it.
  it "reports an incomplete turn's reason unless the token limit cut it" do
    {
      "max_output_tokens" => Crig::Completion::StopReason.length,
      "content_filter"    => Crig::Completion::StopReason.error("Provider finish_reason: content_filter"),
      "max_tool_calls"    => Crig::Completion::StopReason.error("Response incomplete: max_tool_calls"),
    }.each do |reason, expected|
      body = SC.sample_response("incomplete")
      body.as_h["incomplete_details"] = sc_json(%({"reason": #{reason.to_json}}))
      body.as_h["output"] = JSON::Any.new([SC.message("msg_1", "partial")])

      response = Crig::Providers::OpenAI.decode_terminal_response(SC.wire, SC.request, body)
      response.stop.should eq(expected)
      response.text.should eq("partial")
    end
  end

  # A reply names the model and response it came from.
  it "names the model and response a reply came from" do
    response = SC.whole([SC.message("msg_1", "hi")])
    turn = response.message || raise "one assistant turn"
    origin = turn.origin || raise "a decoded turn has an origin"

    origin.api.as_str.should eq("openai.responses")
    origin.provider.should eq("openai")
    origin.model.should eq("gpt-5.4")
    origin.response_id.should eq("resp_123")
  end

  # A failed or cancelled reply ends the turn in an error, so it never replays.
  it "ends a failed or cancelled reply in an error" do
    ["failed", "cancelled"].each do |status|
      body = SC.sample_response(status)
      body.as_h["output"] = JSON::Any.new([SC.message("msg_1", "partial")])

      response = Crig::Providers::OpenAI.decode_terminal_response(SC.wire, SC.request, body)
      response.stop.failure?.should be_true
    end
  end

  # A content part, summary part or call status of a kind rig does not model
  # decodes and keeps its item, in both modes.
  it "keeps unmodeled nested kinds in both modes" do
    output = [
      sc_json(%({"type": "reasoning", "id": "rs_1", "summary": [
        {"type": "summary_text", "text": "Think."},
        {"type": "summary_image", "url": "u"}
      ]})),
      sc_json(%({"type": "message", "id": "msg_1", "role": "assistant", "status": "completed",
        "content": [
          {"type": "output_text", "text": "Done.", "annotations": []},
          {"type": "output_audio", "transcript": "Done."}
        ]})),
      sc_json(%({"type": "function_call", "id": "fc_1", "call_id": "call_1", "name": "lookup",
        "arguments": "{}", "status": "searching"})),
    ]

    [
      SC.stream(SC.restated(output)),
      SC.whole(output),
    ].each do |response|
      SC.natives(response).should eq(output)
    end
  end

  # Every status the API documents, and every incomplete reason, has its own
  # finish; anything else is a failed turn.
  it "maps every documented status explicitly" do
    incomplete = ->(reason : String) { sc_json(%({"status": "incomplete", "incomplete_details": {"reason": #{reason.to_json}}})) }
    failed = ->(status : String) { sc_json(%({"status": #{status.to_json}, "error": {"code": "server_error", "message": "boom"}})) }
    cases = [
      {sc_json(%({"status": "completed"})), Crig::Completion::FinishReason::Kind::Stop, nil, false},
      {incomplete.call("max_output_tokens"), Crig::Completion::FinishReason::Kind::Length, nil, false},
      {incomplete.call("content_filter"), Crig::Completion::FinishReason::Kind::ContentFilter, nil, true},
      {incomplete.call("max_tool_calls"), Crig::Completion::FinishReason::Kind::Other, "incomplete: max_tool_calls", true},
      {sc_json(%({"status": "incomplete"})), Crig::Completion::FinishReason::Kind::Other, "incomplete", true},
      {failed.call("failed"), Crig::Completion::FinishReason::Kind::Other, "failed", true},
      {failed.call("cancelled"), Crig::Completion::FinishReason::Kind::Other, "cancelled", true},
      {sc_json(%({"status": "queued"})), Crig::Completion::FinishReason::Kind::Other, "queued", true},
      {sc_json(%({"status": "in_progress"})), Crig::Completion::FinishReason::Kind::Other, "in_progress", true},
      {sc_json(%({"status": "paused"})), Crig::Completion::FinishReason::Kind::Other, "paused", true},
      {sc_json(%({})), Crig::Completion::FinishReason::Kind::Stop, nil, false},
    ]

    cases.each do |(status, kind, other, fails)|
      body = JSON.parse(status.to_json)
      body.as_h["output"] = JSON::Any.new([SC.message("msg_1", "Done.")])
      response = Crig::Providers::OpenAI.decode_terminal_response(SC.wire, SC.request, body)

      finish = response.finish_reason || raise "a decoded reply states a finish"
      finish.kind.should eq(kind)
      finish.other.should eq(other)
      response.stop.failure?.should eq(fails)
      if status["error"]?
        response.stop.should eq(Crig::Completion::StopReason.error("server_error: boom"))
      end
    end
  end

  # `response.incomplete` is an incomplete turn whatever its `status` says: the
  # output cap is `Length`, any other reason or none fails the turn.
  it "reads an incomplete event as incomplete whatever its status says" do
    [
      {nil, "max_output_tokens", Crig::Completion::StopReason.length},
      {"completed", "max_output_tokens", Crig::Completion::StopReason.length},
      {nil, nil, nil},
      {"completed", nil, nil},
      {nil, "content_filter", nil},
    ].each do |(status, reason, stop)|
      response_body = SC.sample_response("incomplete")
      if status
        response_body.as_h["status"] = JSON::Any.new(status)
      else
        response_body.as_h.delete("status")
      end
      response_body.as_h["incomplete_details"] =
        reason ? sc_json(%({"reason": #{reason.to_json}})) : JSON::Any.new(nil)
      response_body.as_h["output"] = JSON::Any.new([SC.message("msg_1", "partial")])

      response = SC.stream([
        SC.item_done(0, 1, SC.message("msg_1", "partial")),
        SC.event("response.incomplete", sequence_number: 2_i64, response: response_body),
      ])
      if stop
        response.stop.should eq(stop)
      else
        response.stop.failure?.should be_true
      end
    end
  end
end

describe "the Responses stream's replay identity (pinned streaming/tests.rs)" do
  # An item `output_item.added` announced and no done item finished keeps no
  # provider item: its snapshot is not the item, so the next request rebuilds
  # the text from its fields and sends no reasoning.
  it "replays an item never done from its fields" do
    incomplete = SC.sample_response("incomplete")
    incomplete.as_h["incomplete_details"] = sc_json(%({"reason": "max_output_tokens"}))
    events = [
      SC.event("response.output_item.added", output_index: 0_i64,
        item: sc_json(%({"type": "reasoning", "id": "rs_1", "summary": []}))),
      SC.event("response.reasoning_summary_text.delta", output_index: 0_i64, delta: "Thinking"),
      SC.event("response.output_item.added", output_index: 1_i64,
        item: sc_json(%({"type": "message", "id": "msg_1", "status": "in_progress", "role": "assistant", "content": []}))),
      SC.event("response.output_text.delta", output_index: 1_i64, delta: "Hello there"),
      SC.event("response.output_item.added", output_index: 2_i64,
        item: sc_json(%({"type": "web_search_call", "id": "ws_1", "status": "in_progress"}))),
      SC.event("response.incomplete", response: incomplete),
    ]
    response = SC.stream(events)

    response.stop.should eq(Crig::Completion::StopReason.length)
    response.choice.all?(&.native_item.nil?).should be_true
    input = SC.replayed_input(response)
    assistant = input.reject { |item| item["role"]?.try(&.as_s?) == "user" }
    assistant.size.should eq(1)
    assistant.first["content"].as_a.first["text"].as_s.should eq("Hello there")
    input.to_json.should_not contain("ws_1")
  end

  # A call `output_item.added` announced and no done item finished fails the
  # turn, as pi refuses it: its arguments may be cut off, and without its item it
  # cannot replay beside the reasoning before it.
  it "fails the turn for a call added but never done" do
    response = SC.stream([
      SC.item_added(0, 0, sc_json(%({"type": "function_call", "id": "fc_1", "call_id": "call_1", "name": "lookup", "arguments": ""}))),
      SC.event("response.function_call_arguments.delta", output_index: 0_i64, delta: %({"q":)),
      SC.event("response.function_call_arguments.delta", output_index: 0_i64, delta: %("rig"})),
      SC.event("response.function_call_arguments.done", output_index: 0_i64, arguments: %({"q":"rig"})),
      SC.completed_with(4, [] of JSON::Any),
    ])
    response.stop.failure?.should be_true

    restated = SC.stream([
      SC.item_added(0, 0, sc_json(%({"type": "function_call", "id": "fc_1", "call_id": "call_1", "name": "lookup", "arguments": ""}))),
      SC.completed_with(1, [SC.function_call("fc_1", "call_1", %({"q":"rig"}))]),
    ])
    restated.stop.should eq(Crig::Completion::StopReason.tool_use)
    SC.natives(restated).should eq([SC.function_call("fc_1", "call_1", %({"q":"rig"}))])
  end

  # pi's pairing rule: an edit of any one of `rs_1, msg_1, fc_1` keeps every item
  # id in the next request. An edited block is rebuilt under its item's
  # identity: reasoning keeps its id and ciphertext, text its id and phase, a
  # call its id.
  it "keeps reasoning, message and call ids across an edit of each one" do
    output = [
      SC.reasoning("rs_1", ["Plan."]),
      SC.message("msg_1", "Looking.", "commentary"),
      SC.function_call("fc_1", "call_1", %({"q":"rig"})),
    ]
    (0..2).each do |edited|
      response = SC.whole(output)
      block = response.choice[edited]
      replacement = case block.kind
                    in .reasoning?
                      stored = block.reasoning.not_nil!
                      reasoning = Crig::Completion::Reasoning.new(stored.text + " (edited)", stored.redacted?)
                      reasoning.native = stored.native
                      Crig::Completion::AssistantContent.new(Crig::Completion::AssistantContent::Kind::Reasoning, reasoning: reasoning)
                    in .text?
                      stored = block.text.not_nil!
                      text = Crig::Completion::Text.new(stored.text + " (edited)")
                      text.native = stored.native
                      Crig::Completion::AssistantContent.new(Crig::Completion::AssistantContent::Kind::Text, text: text)
                    in .tool_call?
                      call = block.tool_call.not_nil!
                      arguments = call.function.arguments.as_h
                      arguments["q"] = JSON::Any.new("edited")
                      edited_call = Crig::Completion::ToolCall.new(
                        call.id,
                        Crig::Completion::ToolFunction.new(call.function.name, JSON::Any.new(arguments)),
                      )
                      edited_call.native = call.native
                      Crig::Completion::AssistantContent.new(
                        Crig::Completion::AssistantContent::Kind::ToolCall,
                        tool_call: edited_call,
                      )
                    in .image?, .opaque?
                      raise "block #{edited} has no editable kind"
                    end
      response.choice[edited] = replacement
      response.choice[edited].native_item.should be_nil

      input = SC.replayed_input(response)
      input.compact_map(&.["id"]?).should eq(["rs_1", "msg_1", "fc_1"])
      items = input.select { |item| item.as_h.has_key?("id") }
      items[1]["phase"].as_s.should eq("commentary")
      if edited == 0
        items[0]["encrypted_content"].as_s.should eq(output[0]["encrypted_content"].as_s)
        items[0]["summary"].as_a.first["text"].as_s.should eq("Plan. (edited)")
      end
    end
  end

  # A stream that names no output index folds into the turn its whole reply
  # does, every item in its place.
  it "agrees with the whole reply when the stream names no output indices" do
    replies = [
      SC.every_kind,
      [
        SC.reasoning("rs_1", ["First."]),
        SC.message("msg_1", "Between."),
        SC.reasoning("rs_2", ["Second."]),
        SC.function_call("fc_1", "call_1", %({"q":"rig"})),
      ],
    ]
    replies.each do |output|
      unary = SC.whole(output)
      streamed = SC.stream(SC.without_indices(SC.restated(output)))
      SC.numbered(streamed.message).should eq(SC.numbered(unary.message))
    end
  end

  # Reasoning done without its ciphertext (`store: true`) keeps its item when the
  # next item opens in a stream that names no output index, so the message after
  # it replays with it.
  it "keeps reasoning done without ciphertext in a stream without indices" do
    thought = SC.reasoning("rs_1", ["Plan."])
    thought.as_h.delete("encrypted_content")
    output = [thought, SC.message("msg_1", "Hello")]

    response = SC.stream(SC.without_indices(SC.restated(output)))
    SC.natives(response).should eq(output)
    SC.replayed_ids(response).should eq(["rs_1", "msg_1"])
  end

  # Text streamed with no index and no item events, then a terminal that states
  # reasoning before that message: the text is said once, and both blocks hold
  # the provider's items in the terminal's order.
  it "does not repeat text streamed without indices for a terminal-only item" do
    events = [
      SC.event("response.output_text.delta", delta: "Hel"),
      SC.event("response.output_text.delta", delta: "lo"),
      SC.completed_with(2, [SC.reasoning("rs_1", ["Why."]), SC.message("msg_1", "Hello")]),
    ]
    response = SC.stream(events)

    response.text.should eq("Hello")
    SC.natives(response).should eq([SC.reasoning("rs_1", ["Why."]), SC.message("msg_1", "Hello")])
  end

  # A done item that contradicts what streamed states the block's whole text and
  # stays its native, as pi takes the done item.
  it "states the block when a done item contradicts its deltas" do
    output = [SC.reasoning("rs_1", ["Plan B."]), SC.message("msg_1", "Hello")]
    events = SC.restated(output).map do |event|
      fields = event.as_h.dup
      case fields["type"]?.try(&.as_s?)
      when "response.output_text.delta"            then fields["delta"] = JSON::Any.new("Bye")
      when "response.reasoning_summary_text.delta" then fields["delta"] = JSON::Any.new("Plan A")
      end
      JSON::Any.new(fields)
    end
    response = SC.stream(events)

    response.text.should eq("Hello")
    response.reasoning.should eq("Plan B.")
    SC.natives(response).should eq(output)
  end

  # An item that names no `type` is kept in history and never sent back, as pi
  # drops it.
  it "never replays an item without a type" do
    output = [
      sc_json(%({"id": "x_1", "payload": {"n": 1}})),
      SC.message("msg_1", "Noted."),
    ]
    [SC.whole(output), SC.stream(SC.restated(output))].each do |response|
      first = response.choice.first
      first.kind.opaque?.should be_true
      first.opaque.not_nil!.replay?.should be_false
      SC.replayed_ids(response).should eq(["msg_1"])
    end
  end

  # Raw `reasoning_text` deltas whose done item states no text keep the block's
  # text, and the item stays as the provider stated it: written in as a summary,
  # it would replay one the provider never produced.
  it "does not write raw reasoning text into the item as a summary" do
    done = sc_json(%({"type": "reasoning", "id": "rs_1", "summary": [],
      "encrypted_content": "ENC", "status": "completed"}))
    response = SC.stream([
      SC.item_added(0, 1, sc_json(%({"type": "reasoning", "id": "rs_1", "summary": []}))),
      SC.event("response.reasoning_text.delta", output_index: 0_i64, item_id: "rs_1",
        content_index: 0_i64, sequence_number: 2_i64, delta: "raw chain"),
      SC.item_done(0, 3, done),
      SC.completed_with(4, [done]),
    ])

    response.choice.size.should eq(1)
    block = response.choice.first
    block.kind.reasoning?.should be_true
    block.reasoning.not_nil!.text.should eq("raw chain")
    block.native_item.should eq(done)
  end

  # The cost a Responses reply reports is its total in USD: xAI counts 10^10
  # ticks per USD and OpenRouter states USD credits. A reply that reports none
  # leaves the cost to the catalog.
  it "reads a reported cost as its total in USD" do
    usage_of = ->(extra : JSON::Any) do
      usage = sc_json(%({"input_tokens": 10, "output_tokens": 5, "total_tokens": 15}))
      extra.as_h.each { |key, value| usage.as_h[key] = value }
      Crig::Providers::OpenAI::ResponsesNative.usage(usage).cost
    end

    usage_of.call(sc_json(%({"cost_in_usd_ticks": 184183500})))
      .should eq(Crig::Completion::Cost.from_total(0.018_418_35))
    usage_of.call(sc_json(%({"cost": 0.0000295, "cost_details": {"upstream_inference_cost": 0.0000295}})))
      .should eq(Crig::Completion::Cost.from_total(0.000_029_5))
    usage_of.call(sc_json(%({"cost": "0.25"})))
      .should eq(Crig::Completion::Cost.from_total(0.25))
    usage_of.call(sc_json(%({"cost": null}))).should be_nil
    usage_of.call(sc_json(%({}))).should be_nil
  end
end

# The whole Responses replies a provider's cassettes record: each unary body, and
# the response object each recorded stream's terminal restates.
private def recorded_whole_replies(provider : String) : Array(JSON::Any)
  root = File.join(Crig::Cassette.cassettes_dir, provider)
  replies = [] of JSON::Any
  whole = ->(fields : Hash(String, JSON::Any)) do
    fields["object"]?.try(&.as_s?) == "response" &&
    fields["status"]?.try(&.as_s?) == "completed" &&
    fields["output"]?.try(&.as_a?) != nil
  end
  Dir.glob(File.join(root, "**", "*.yaml")).sort.each do |file|
    next if File.basename(file).starts_with?(".")

    Crig::Cassette::Recording.load(file).interactions.each do |interaction|
      body = interaction.response.body
      if body.lstrip.starts_with?('{')
        document = JSON.parse(body)
        if fields = document.as_h?
          replies << document if whole.call(fields)
        end
        next
      end
      body.each_line do |line|
        stripped = line.strip
        next unless stripped.starts_with?("data:")

        payload = stripped.byte_slice(5, stripped.bytesize - 5).strip
        next if payload.empty?

        begin
          event = JSON.parse(payload)
        rescue JSON::ParseException
          next
        end
        next unless event["type"]?.try(&.as_s?) == "response.completed"
        response = event["response"]? || next
        if fields = response.as_h?
          replies << response if whole.call(fields)
        end
      end
    end
  end
  replies
end

private def streaming_chatgpt_wire
  Crig::Providers::OpenAI::OpenAIConfig.with_key(
    Crig::Providers::OpenAI::Wire::Dialects::CHATGPT, "token",
  ).responses("gpt-5.4")
end

describe "recorded whole replies (pinned streaming/tests.rs)" do
  # Every whole reply the family's cassettes record folds into the same turn
  # restated as a stream, through the shared restate-as-stream harness.
  it "agrees with its restatement as a stream" do
    checked = 0
    [
      {"openai", SC.wire},
      {"xai", SC.wire},
      {"copilot", SC.wire},
      {"chatgpt", streaming_chatgpt_wire},
    ].each do |(provider, wire)|
      recorded_whole_replies(provider).each do |document|
        unary = Crig::Providers::OpenAI.decode_terminal_response(wire, SC.request, document)
        streamed = SC.stream_with(wire, SC.restated_body(document))
        SC.numbered(streamed.message).should eq(SC.numbered(unary.message)),
          "#{provider}/#{document["id"]?.try(&.as_s?)}"
        checked += 1
      end
    end
    checked.should be > 100
  end
end
