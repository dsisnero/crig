require "../../../../spec_helper"
require "../../../../support/gemini_interactions"

# The Interactions decoder (upstream
# `providers/gemini/interactions_api/streaming.rs::InteractionsDecoder`): one
# state machine folds the whole interaction resource a unary reply delivers and
# the step events of a streamed one, so both transports normalize alike.
#
# The cells are upstream's, from `interactions_api/streaming/tests.rs` (the
# frame classification, the truncation, the step fold, the announced arguments,
# the wire identity, the signatures and the in-band abort) and
# `interactions_api/tests.rs` (the unary resource and the streamed turn folding
# to one shape).
private alias InteractionsWire = Crig::Providers::Gemini::Interactions

describe InteractionsWire::InteractionsDecoder do
  describe "frame classification" do
    it "reads a status update that states no interaction id as itself" do
      event = InteractionsWire::InteractionsFrame.classify(
        %({"event_type":"interaction.status_update","status":"in_progress"}),
      )

      event.kind.known?.should be_true
      decoded = event.known.as(InteractionsWire::InteractionsEvent)
      decoded.kind.sse?.should be_true
      sse = decoded.sse.not_nil!
      sse.kind.interaction_status_update?.should be_true
      sse.interaction_id.should eq("")
    end

    it "treats a tagged frame that fails its decode as corrupt, not a whole interaction" do
      # A `step.stop` without its index: its `status` key must never let it pass
      # for a whole interaction, which would end the reply as if completed.
      event = InteractionsWire::InteractionsFrame.classify(
        %({"event_type":"step.stop","status":"completed"}),
      )

      event.kind.corrupt?.should be_true
    end

    it "decodes an untagged interaction resource whole" do
      event = InteractionsWire::InteractionsFrame.classify(
        %({"id":"v1_1","object":"interaction","status":"completed","steps":[]}),
      )

      event.kind.known?.should be_true
      decoded = event.known.as(InteractionsWire::InteractionsEvent)
      decoded.kind.whole?.should be_true
      decoded.whole.not_nil!.is_completed.should be_true
    end

    it "reads an unlisted tag as unmodeled and broken JSON as corrupt" do
      InteractionsWire::InteractionsFrame.classify(%({"event_type":"something.future","x":1}))
        .kind.unknown?.should be_true
      InteractionsWire::InteractionsFrame.classify("not json").kind.corrupt?.should be_true
    end
  end

  describe "the streamed turn" do
    it "truncates a stream that ends without interaction.completed" do
      stream = gemini_interactions_stream_items([
        %({"event_type":"step.delta","index":0,"delta":{"type":"text","text":"hi"}}),
      ])
      items, error = gemini_interactions_drain(stream)

      gemini_interactions_texts(items).should eq(["hi"])
      error.should_not be_nil
      error.not_nil!.truncated?.should be_true
    end

    it "yields every convertible item of a model_output step" do
      stream = gemini_interactions_stream_items([
        %({"event_type":"step.start","index":0,"step":{"type":"model_output","content":[{"type":"text","text":"answer: "},{"type":"function_call","name":"add","arguments":{"x":1},"id":"fc_9"}]}}),
        %({"event_type":"interaction.completed","interaction":{"id":"int_1","status":"completed"}}),
      ])
      items, error = gemini_interactions_drain(stream)

      error.should be_nil
      gemini_interactions_texts(items).should eq(["answer: "])
      calls = gemini_interactions_calls(items)
      calls.size.should eq(1)
      calls.first.function.name.should eq("add")
      calls.first.function.arguments.should eq(JSON.parse(%({"x":1})))
    end

    it "never concatenates announced arguments with streamed fragments" do
      stream = gemini_interactions_stream_items([
        %({"event_type":"step.start","index":1,"step":{"arguments":{"x":1},"id":"fc_1","name":"add","type":"function_call"}}),
        %({"delta":{"arguments":"{\\"x\\":1}","type":"arguments_delta"},"event_type":"step.delta","index":1}),
        %({"event_type":"step.stop","index":1}),
        %({"event_type":"interaction.completed","interaction":{"id":"int_1","status":"completed"}}),
      ])
      items, error = gemini_interactions_drain(stream)

      error.should be_nil
      calls = gemini_interactions_calls(items)
      calls.size.should eq(1)
      # Streamed fragments are the arguments; the announce payload is never
      # prepended (`{..}{..}` would not parse).
      calls.first.function.arguments.should eq(JSON.parse(%({"x":1})))
    end

    it "finalizes a call with its announced arguments when no fragments arrive" do
      stream = gemini_interactions_stream_items([
        %({"event_type":"step.start","index":1,"step":{"arguments":{"x":7},"id":"fc_1","name":"add","type":"function_call"}}),
        %({"event_type":"step.stop","index":1}),
        %({"event_type":"interaction.completed","interaction":{"id":"int_1","status":"completed"}}),
      ])
      items, error = gemini_interactions_drain(stream)

      error.should be_nil
      calls = gemini_interactions_calls(items)
      calls.size.should eq(1)
      calls.first.function.arguments.should eq(JSON.parse(%({"x":7})))
    end

    it "carries a single wire identity on a streamed call" do
      stream = gemini_interactions_stream_items([
        %({"event_type":"step.start","index":1,"step":{"arguments":{},"id":"fc_1","name":"add","type":"function_call"}}),
        %({"delta":{"arguments":"{\\"x\\":1}","type":"arguments_delta"},"event_type":"step.delta","index":1}),
        %({"event_type":"step.stop","index":1}),
        %({"event_type":"interaction.completed","interaction":{"id":"int_1","status":"completed"}}),
      ])
      items, _error = gemini_interactions_drain(stream)

      provider = gemini_interactions_calls(items).first.provider
      provider.should_not be_nil
      # A single-identifier wire never fabricates a dual identity.
      provider.not_nil!.call_id.should eq("fc_1")
      provider.not_nil!.item_id.should be_nil
    end

    it "keeps an announced call when step.stop never arrives" do
      stream = gemini_interactions_stream_items([
        %({"event_type":"step.start","index":1,"step":{"arguments":{},"id":"fc_1","name":"get_weather","type":"function_call"}}),
        %({"delta":{"arguments":"{\\"city\\":\\"Paris\\"}","type":"arguments_delta"},"event_type":"step.delta","index":1}),
        %({"event_type":"interaction.completed","interaction":{"id":"int_1","status":"completed"}}),
      ])
      items, error = gemini_interactions_drain(stream)

      error.should be_nil
      calls = gemini_interactions_calls(items)
      calls.size.should eq(1)
      calls.first.function.name.should eq("get_weather")
      calls.first.function.arguments.should eq(JSON.parse(%({"city":"Paris"})))
      calls.first.provider.not_nil!.call_id.should eq("fc_1")

      response = stream.finish
      response.choice.count(&.kind.tool_call?).should eq(1)
    end

    it "ends the reply at an in-band error and reads no later frame" do
      stream = gemini_interactions_stream_items([
        %({"event_type":"step.delta","index":0,"delta":{"type":"text","text":"hi"}}),
        %({"event_type":"error","error":{"code":"internal","message":"boom"}}),
        %({"event_type":"step.delta","index":0,"delta":{"type":"text","text":"dead"}}),
        %({"event_type":"something.future","payload":{"x":1}}),
        %({"event_type":"interaction.completed","interaction":{"id":"int_1","status":"completed"}}),
      ])
      items, error = gemini_interactions_drain(stream)

      # The content before the error survives; nothing after it is read — no
      # later text, no unmodeled passthrough, no terminal.
      gemini_interactions_texts(items).should eq(["hi"])
      items.any?(&.kind.unknown?).should be_false
      error.should_not be_nil
      error.not_nil!.kind.provider_response?.should be_true
    end

    it "completes an accumulated reasoning block with its signature" do
      stream = gemini_interactions_stream_items([
        %({"event_type":"step.delta","index":0,"delta":{"type":"thought_summary","content":{"type":"text","text":"think1 "}}}),
        %({"event_type":"step.delta","index":0,"delta":{"type":"thought_summary","content":{"type":"text","text":"think2"}}}),
        %({"event_type":"step.delta","index":0,"delta":{"type":"thought_signature","signature":"sig-abc"}}),
        %({"event_type":"step.delta","index":1,"delta":{"type":"text","text":"answer"}}),
      ])
      items, _error = gemini_interactions_drain(stream)

      blocks = gemini_interactions_reasoning(items)
      blocks.size.should eq(1)
      block = blocks.first
      block.content.size.should eq(1)
      block.content.first.text.should eq("think1 think2")
      block.content.first.signature.should eq("sig-abc")
    end

    it "keeps a signature that arrives with no summary text" do
      stream = gemini_interactions_stream_items([
        %({"event_type":"step.delta","index":0,"delta":{"type":"thought_signature","signature":"sig-only"}}),
        %({"event_type":"step.delta","index":1,"delta":{"type":"text","text":"answer"}}),
      ])
      items, _error = gemini_interactions_drain(stream)

      blocks = gemini_interactions_reasoning(items)
      blocks.size.should eq(1)
      blocks.first.content.first.text.should eq("")
      blocks.first.content.first.signature.should eq("sig-only")
    end

    it "reads every whole-item delta kind and every lifecycle event" do
      status = InteractionsWire::InteractionSseEvent.from_json(%({
        "event_type":"interaction.status_update",
        "interaction_id":"interaction-1",
        "status":"requires_action",
        "event_id":"event-1"
      }))
      stop = InteractionsWire::InteractionSseEvent.from_json(%({
        "event_type":"step.stop","index":2,"event_id":"event-2"
      }))
      error = InteractionsWire::InteractionSseEvent.from_json(%({
        "event_type":"error","error":{"code":"bad_request","message":"boom"},"event_id":"event-3"
      }))
      mcp = InteractionsWire::ContentDelta.from_json(%({
        "type":"mcp_server_tool_call","name":"issues.list","server_name":"github",
        "arguments":{"repo":"crig"},"id":"call-7"
      }))
      file_search = InteractionsWire::ContentDelta.from_json(%({
        "type":"file_search_result",
        "result":[{"title":"Policy","text":"Always test.","file_search_store":"kb"}]
      }))
      summary = InteractionsWire::ContentDelta.from_json(%({
        "type":"thought_summary","content":{"type":"image","data":"SGVsbG8=","mime_type":"image/png"}
      }))

      status.kind.interaction_status_update?.should be_true
      status.interaction_id.should eq("interaction-1")
      status.status.not_nil!.kind.requires_action?.should be_true
      status.event_id.should eq("event-1")
      stop.kind.step_stop?.should be_true
      stop.index.should eq(2)
      error.kind.error?.should be_true
      error.error.not_nil!.message.should eq("boom")
      mcp.kind.mcp_server_tool_call?.should be_true
      mcp.mcp_server_tool_call.not_nil!.server_name.should eq("github")
      file_search.kind.file_search_result?.should be_true
      file_search.file_search_result.not_nil!.result.not_nil!.first.title.should eq("Policy")
      summary.kind.thought_summary?.should be_true
      summary.thought_summary.not_nil!.content.kind.image?.should be_true
    end

    it "reads a text delta and a whole function-call delta" do
      text = InteractionsWire::InteractionSseEvent.from_json(
        %({"event_type":"step.delta","index":0,"delta":{"type":"text","text":"Hello"}}),
      )
      text.kind.step_delta?.should be_true
      text.delta.not_nil!.kind.text?.should be_true
      text.delta.not_nil!.text.not_nil!.text.should eq("Hello")

      call = InteractionsWire::InteractionSseEvent.from_json(
        %({"event_type":"step.delta","index":0,"delta":{"type":"function_call","name":"get_weather","arguments":{"location":"Paris"},"id":"call-1"}}),
      )
      call.delta.not_nil!.kind.function_call?.should be_true
      payload = call.delta.not_nil!.function_call.not_nil!
      payload.name.should eq("get_weather")
      payload.id.should eq("call-1")
      payload.arguments.should eq(JSON.parse(%({"location":"Paris"})))
    end
  end

  describe "one reply, two transports" do
    # The unary resource and a streamed turn, pasted from the committed
    # cassettes the upstream cells name.
    unary = %({"created":"1970-01-01T00:00:00Z","id":"v1_REDACTED_1","model":"gemini-3-flash-preview","object":"interaction","service_tier":"standard","status":"completed","steps":[{"signature":"signature_REDACTED_1","type":"thought"},{"content":[{"text":"1. Hummingbirds are the only birds capable of flying **backwards**.","type":"text"}],"type":"model_output"}],"updated":"1970-01-01T00:00:00Z","usage":{"total_cached_tokens":0,"total_input_tokens":14,"total_output_tokens":34,"total_thought_tokens":222,"total_tokens":270,"total_tool_use_tokens":0}})

    streamed = [
      %({"event_type":"interaction.created","interaction":{"id":"v1_REDACTED_1","model":"gemini-3-flash-preview","object":"interaction","status":"in_progress"}}),
      %({"event_type":"step.start","index":0,"step":{"type":"thought"}}),
      %({"event_type":"step.delta","index":0,"delta":{"type":"thought_signature","signature":"signature_REDACTED_1"}}),
      %({"event_type":"step.stop","index":0}),
      %({"event_type":"step.start","index":1,"step":{"type":"model_output"}}),
      %({"event_type":"step.delta","index":1,"delta":{"type":"text","text":"1. Hummingbirds are the only birds capable of flying **backwards**."}}),
      %({"event_type":"step.stop","index":1}),
      %({"event_type":"interaction.completed","interaction":{"id":"v1_REDACTED_1","model":"gemini-3-flash-preview","object":"interaction","status":"completed","usage":{"total_input_tokens":14,"total_output_tokens":32,"total_thought_tokens":806,"total_tokens":852,"total_tool_use_tokens":0}}}),
    ]

    it "folds a unary resource and a streamed turn to the same shape" do
      buffered = gemini_interactions_unary(unary, "gemini-3-flash-preview")
      streamed_response = gemini_interactions_stream(streamed, "gemini-3-flash-preview")

      gemini_interactions_shape(buffered).should eq(gemini_interactions_shape(streamed_response))
      gemini_interactions_shape(buffered).should eq(
        {["reasoning", "text"], "signature_REDACTED_1"},
      )
      buffered.response_id.should eq("v1_REDACTED_1")
      buffered.model.should eq("gemini-3-flash-preview")
      # Output counts the thoughts the API reports beside it.
      buffered.usage.output_tokens.should eq(34 + 222)
      streamed_response.usage.output_tokens.should eq(32 + 806)
      buffered.finish_reason.not_nil!.kind.stop?.should be_true
      streamed_response.finish_reason.not_nil!.kind.stop?.should be_true
      buffered.choice.last.text.not_nil!.text.should eq(
        "1. Hummingbirds are the only birds capable of flying **backwards**.",
      )
    end

    it "keeps the interaction document each reply carries" do
      buffered = gemini_interactions_unary(unary, "gemini-3-flash-preview")
      # A unary reply's bytes are the resource, so `raw` is it.
      interaction = InteractionsWire::Interaction.from_json(buffered.raw_response.to_json)
      interaction.id.should eq("v1_REDACTED_1")
      interaction.is_terminal.should be_true

      streamed_response = gemini_interactions_stream(streamed, "gemini-3-flash-preview")
      # A streamed reply's document is the resource too: the wire's reassembler
      # rebuilds the steps `interaction.completed` leaves out.
      rebuilt = InteractionsWire::Interaction.from_json(streamed_response.raw_response.to_json)
      rebuilt.id.should eq("v1_REDACTED_1")
      rebuilt.model.should eq("gemini-3-flash-preview")
      rebuilt.is_terminal.should be_true
      rebuilt.steps.map(&.kind).should eq(interaction.steps.map(&.kind))
    end
  end
end
