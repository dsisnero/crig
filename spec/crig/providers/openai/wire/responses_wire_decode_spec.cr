require "../../../../spec_helper"

# Upstream `providers/openai/responses_api/wire/tests.rs` and
# `responses_api/streaming/tests.rs`, driven through `driver::Model` over the
# HTTP transport: the Responses wire's decoder folds a turn's unary body and the
# stream of that same turn to one answer, assembles its parts and calls from
# frames, and reports what the provider stated when it failed.
private def responses_wire(
  contract : Crig::Providers::OpenAI::Wire::ResponsesContract = Crig::Providers::OpenAI::Wire::ResponsesContract::Openai,
) : Crig::Providers::OpenAI::Responses
  # The contract is the dialect's, so the wire a stored configuration rebuilds
  # is the one the matching dialect builds.
  dialect = case contract
            in .openai? then Crig::Providers::OpenAI::Wire::Dialects::OPENAI
            in .xai?    then Crig::Providers::OpenAI::Wire::Dialects::XAI
            in .codex?  then Crig::Providers::OpenAI::Wire::Dialects::CHATGPT
            end
  Crig::Providers::OpenAI::OpenAIConfig.with_key(dialect, "test-key").responses("gpt-4o")
end

private def responses_request : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(
    chat_history: [Crig::Completion::Message.user("say hi")],
  )
end

# Fold a turn's unary body through the wire, as `Model#call` does.
private def responses_wire_unary(
  body : String,
  contract : Crig::Providers::OpenAI::Wire::ResponsesContract = Crig::Providers::OpenAI::Wire::ResponsesContract::Openai,
) : Crig::Completion::CompletionResponse(JSON::Any)
  client = HttpTransportSpecClient.new(body: body.to_slice)
  Crig::Driver::Model.new(responses_wire(contract), Crig::Driver::HttpTransport.new(client))
    .call(responses_request)
end

# Fold a turn's stream through the wire, as `Model#stream` does, draining every
# frame first.
private def responses_wire_stream(
  events : Array(JSON::Any),
  contract : Crig::Providers::OpenAI::Wire::ResponsesContract = Crig::Providers::OpenAI::Wire::ResponsesContract::Openai,
) : Crig::Completion::CompletionResponse(JSON::Any)
  chunks = events.map { |event| "data: #{event.to_json}\n\n".to_slice }
  client = HttpTransportSpecClient.new(chunks: chunks)
  Crig::Driver::Model.new(responses_wire(contract), Crig::Driver::HttpTransport.new(client))
    .stream(responses_request).finish
end

# What folding a turn's stream through the wire raises.
private def responses_wire_stream_error(
  events : Array(JSON::Any),
  contract : Crig::Providers::OpenAI::Wire::ResponsesContract = Crig::Providers::OpenAI::Wire::ResponsesContract::Openai,
) : Crig::ProviderError
  responses_wire_stream(events, contract)
  raise "the reply must fail"
rescue error : Crig::ProviderError
  error
end

private def responses_text(response : Crig::Completion::CompletionResponse(JSON::Any)) : String
  response.choice.compact_map { |part| part.kind.text? ? part.text.try(&.text) : nil }.join
end

describe Crig::Providers::OpenAI::ResponsesDecoder do
  describe "unary and streamed fold parity (upstream #2636)" do
    it "folds a text turn alike from its unary body and its stream" do
      events = [
        ResponsesFoldFixtures.event("response.output_item.added", 1, {
          "output_index" => JSON::Any.new(0_i64),
          "item"         => ResponsesFoldFixtures.message_item("msg_1", "", "in_progress"),
        }),
        ResponsesFoldFixtures.event("response.output_text.delta", 2, {
          "item_id"       => JSON::Any.new("msg_1"),
          "output_index"  => JSON::Any.new(0_i64),
          "content_index" => JSON::Any.new(0_i64),
          "delta"         => JSON::Any.new("Hi there"),
        }),
        ResponsesFoldFixtures.event("response.output_item.done", 3, {
          "output_index" => JSON::Any.new(0_i64),
          "item"         => ResponsesFoldFixtures.message_item("msg_1", "Hi there"),
        }),
        ResponsesFoldFixtures.completed(
          4, [ResponsesFoldFixtures.message_item("msg_1", "Hi there")], ResponsesFoldFixtures.usage(9, 4)),
      ]

      unary = responses_wire_unary(ResponsesFoldFixtures.terminal_body(events))
      streamed = responses_wire_stream(events)

      streamed.choice.should eq(unary.choice)
      responses_text(streamed).should eq("Hi there")
      streamed.usage.should eq(unary.usage)
      streamed.usage.total_tokens.should eq(13)
      streamed.response_id.should eq(unary.response_id)
      streamed.message_id.should eq(unary.message_id)
      streamed.finish_reason.should eq(unary.finish_reason)
    end

    it "folds a tool turn alike from its unary body and its stream" do
      call = ResponsesFoldFixtures.function_call_item("fc_1", "call_1", "lookup", %({"q":"rust"}))
      events = [
        ResponsesFoldFixtures.event("response.output_item.added", 1, {
          "output_index" => JSON::Any.new(0_i64),
          "item"         => ResponsesFoldFixtures.function_call_item("fc_1", "call_1", "lookup", ""),
        }),
        ResponsesFoldFixtures.event("response.function_call_arguments.delta", 2, {
          "item_id"      => JSON::Any.new("fc_1"),
          "output_index" => JSON::Any.new(0_i64),
          "delta"        => JSON::Any.new(%({"q":"rust"})),
        }),
        ResponsesFoldFixtures.event("response.output_item.done", 3, {
          "output_index" => JSON::Any.new(0_i64),
          "item"         => call,
        }),
        ResponsesFoldFixtures.completed(4, [call], ResponsesFoldFixtures.usage(7, 3)),
      ]

      unary = responses_wire_unary(ResponsesFoldFixtures.terminal_body(events))
      streamed = responses_wire_stream(events)

      streamed.choice.map(&.kind).should eq(unary.choice.map(&.kind))
      streamed.choice.first.kind.tool_call?.should be_true
      streamed.choice.first.tool_call.try(&.function.name).should eq("lookup")
      streamed.choice.first.tool_call.try(&.function.arguments)
        .should eq(unary.choice.first.tool_call.try(&.function.arguments))
      streamed.choice.first.tool_call.try(&.provider).try(&.call_id)
        .should eq(unary.choice.first.tool_call.try(&.provider).try(&.call_id))
      streamed.usage.should eq(unary.usage)
      streamed.response_id.should eq(unary.response_id)
    end

    it "keeps a reply's message items as their own text parts" do
      first = ResponsesFoldFixtures.message_item("msg_1", "one")
      second = ResponsesFoldFixtures.message_item("msg_2", "two")
      events = [
        ResponsesFoldFixtures.event("response.output_text.delta", 1, {
          "item_id"       => JSON::Any.new("msg_1"),
          "output_index"  => JSON::Any.new(0_i64),
          "content_index" => JSON::Any.new(0_i64),
          "delta"         => JSON::Any.new("one"),
        }),
        ResponsesFoldFixtures.event("response.output_text.delta", 2, {
          "item_id"       => JSON::Any.new("msg_2"),
          "output_index"  => JSON::Any.new(1_i64),
          "content_index" => JSON::Any.new(0_i64),
          "delta"         => JSON::Any.new("two"),
        }),
        ResponsesFoldFixtures.completed(3, [first, second], ResponsesFoldFixtures.usage(5, 2)),
      ]

      streamed = responses_wire_stream(events)

      parts = streamed.choice.compact_map { |part| part.kind.text? ? part.text.try(&.text) : nil }
      parts.should eq(["one", "two"])
    end
  end

  describe "what the wire reports about a reply" do
    it "surfaces a response.failed chunk as the provider's response" do
      event = JSON.parse({
        "type"            => "response.failed",
        "sequence_number" => 1_i64,
        "response"        => {
          "id"         => "resp_1",
          "object"     => "response",
          "created_at" => 1_i64,
          "status"     => "failed",
          "model"      => "gpt-4o",
          "error"      => {"code" => "server_error", "message" => "maximum context length exceeded"},
          "output"     => [] of JSON::Any,
          "tools"      => [] of JSON::Any,
        },
      }.to_json)

      error = responses_wire_stream_error([event])

      error.kind.provider_response?.should be_true
      error.provider_response.try(&.status).should be_nil
      body = error.provider_response.try(&.body) || ""
      body.should contain("response.failed")
      body.should contain("maximum context length exceeded")
    end

    it "preserves a bare error event's whole payload" do
      event = JSON.parse(%({"type":"error","error":{"message":"boom","code":"server_error"}}))

      error = responses_wire_stream_error([event])

      error.kind.provider_response?.should be_true
      (error.provider_response.try(&.body) || "").should contain("boom")
    end

    it "skips a frame type rig does not model" do
      events = [
        JSON.parse(%({"type":"response.rocket_launch","sequence_number":1})),
        ResponsesFoldFixtures.event("response.output_text.delta", 2, {
          "item_id"       => JSON::Any.new("msg_1"),
          "output_index"  => JSON::Any.new(0_i64),
          "content_index" => JSON::Any.new(0_i64),
          "delta"         => JSON::Any.new("landed"),
        }),
        ResponsesFoldFixtures.completed(
          3, [ResponsesFoldFixtures.message_item("msg_1", "landed")], ResponsesFoldFixtures.usage(2, 1)),
      ]

      responses_text(responses_wire_stream(events)).should eq("landed")
    end

    it "keeps an unmodeled output item verbatim" do
      item = JSON.parse({
        "type"   => "web_search_call",
        "id"     => "ws_001",
        "status" => "completed",
        "action" => {"type" => "search", "queries" => ["rig"]},
      }.to_json)
      events = [
        ResponsesFoldFixtures.event("response.output_item.done", 1, {
          "output_index" => JSON::Any.new(0_i64),
          "item"         => item,
        }),
        ResponsesFoldFixtures.completed(2, [] of JSON::Any, ResponsesFoldFixtures.usage(1, 1)),
      ]

      stream = begin
        chunks = events.map { |event| "data: #{event.to_json}\n\n".to_slice }
        client = HttpTransportSpecClient.new(chunks: chunks)
        Crig::Driver::Model.new(responses_wire, Crig::Driver::HttpTransport.new(client))
          .stream(responses_request)
      end

      opaque_items = [] of JSON::Any
      while streamed = stream.next_item
        if opaque = streamed.event.try(&.content).try(&.opaque)
          opaque_items << opaque.item
        end
      end

      opaque_items.should eq([item])
    end
  end

  describe "reasoning (upstream #2580, #2636)" do
    it "reads an envelope-less frame leniently and keeps one native reasoning part" do
      # The codex gateway's replayed frames omit their envelope bookkeeping;
      # the raw decoder reads them without inventing envelope indices.
      events = [
        JSON.parse(%({"type":"response.reasoning_summary_text.delta","summary_index":0,"sequence_number":1,"delta":"thinking"})),
        JSON.parse(%({"type":"response.output_item.done","sequence_number":2,"item":{"type":"reasoning","id":"rs_1","summary":[{"type":"summary_text","text":"thinking, complete"}],"status":"completed"}})),
        JSON.parse(%({"type":"response.completed","sequence_number":3,"response":{"id":"resp_1","object":"response","created_at":1,"status":"completed","model":"gpt-4o","usage":{"input_tokens":1,"output_tokens":1,"total_tokens":2},"output":[],"tools":[]}})),
      ]

      response = responses_wire_stream(
        events, Crig::Providers::OpenAI::Wire::ResponsesContract::Codex)

      reasoning = response.choice.first.reasoning
      reasoning.should_not be_nil
      reasoning.try(&.native).try(&.item["id"].as_s).should eq("rs_1")
      reasoning.try(&.text).should eq("thinking, complete")
    end

    it "streams raw reasoning text fragments into the reasoning part" do
      events = [
        ResponsesFoldFixtures.event("response.reasoning_text.delta", 1, {
          "item_id"       => JSON::Any.new("rs_1"),
          "output_index"  => JSON::Any.new(0_i64),
          "content_index" => JSON::Any.new(0_i64),
          "delta"         => JSON::Any.new("thinking"),
        }),
        ResponsesFoldFixtures.event("response.output_item.done", 2, {
          "output_index" => JSON::Any.new(0_i64),
          "item"         => JSON.parse({
            "type"    => "reasoning",
            "id"      => "rs_1",
            "summary" => [] of JSON::Any,
            "content" => [{"type" => "reasoning_text", "text" => "thinking"}],
            "status"  => "completed",
          }.to_json),
        }),
        ResponsesFoldFixtures.completed(3, [] of JSON::Any, ResponsesFoldFixtures.usage(1, 1)),
      ]

      response = responses_wire_stream(events)

      reasoning = response.choice.first.reasoning
      reasoning.try(&.native).try(&.item["id"].as_s).should eq("rs_1")
      reasoning.try(&.content.compact_map(&.text)).should eq(["thinking"])
    end
  end
end

# The restatement gaps the legacy fold used to hide (2026-11-22): a terminal's
# array position is not the stream's slot, a snapshot's content parts share one
# text part, and the legacy choice surface still sees a held call's arguments and
# a closed reasoning block.
private def responses_wire_items(
  events : Array(JSON::Any),
) : Tuple(Array(Crig::Streaming::Item(Crig::Streaming::StreamEvent)), Crig::Completion::CompletionResponse(JSON::Any))
  chunks = events.map { |event| "data: #{event.to_json}\n\n".to_slice }
  client = HttpTransportSpecClient.new(chunks: chunks)
  stream = Crig::Driver::Model.new(responses_wire, Crig::Driver::HttpTransport.new(client))
    .stream(responses_request)
  items = [] of Crig::Streaming::Item(Crig::Streaming::StreamEvent)
  stream.each_item { |item| items << item }
  {items, stream.finish}
end

describe "the Responses stream's restatements (upstream #2639)" do
  it "publishes a restated message once when the terminal's slot differs" do
    # The stream states the message at slot 1 and names its deltas with another
    # item id; the terminal restates it at array position 0.
    message = ResponsesFoldFixtures.message_item("msg_2", "Bye.")
    response = responses_wire_stream([
      ResponsesFoldFixtures.event("response.output_item.added", 0, {
        "output_index" => JSON::Any.new(1_i64),
        "item"         => ResponsesFoldFixtures.message_item("msg_2", "Bye.", "in_progress"),
      }),
      ResponsesFoldFixtures.event("response.output_text.delta", 1, {
        "item_id"       => JSON::Any.new("item_b"),
        "output_index"  => JSON::Any.new(1_i64),
        "content_index" => JSON::Any.new(0_i64),
        "delta"         => JSON::Any.new("Bye."),
      }),
      ResponsesFoldFixtures.completed(2, [message], ResponsesFoldFixtures.usage(1, 1)),
    ])

    # One part, not the delta's plus the terminal's.
    response.choice.count(&.kind.text?).should eq(1)
    responses_text(response).should eq("Bye.")
  end

  it "accumulates a snapshot's annotations in content-part order" do
    first = JSON.parse(%({"type":"url_citation","start_index":0,"end_index":4,"url":"https://a.example","title":"A"}))
    second = JSON.parse(%({"type":"url_citation","start_index":0,"end_index":4,"url":"https://b.example","title":"B"}))
    message = JSON.parse({
      "type"    => "message",
      "id"      => "msg_1",
      "role"    => "assistant",
      "status"  => "completed",
      "content" => [
        {"type" => "output_text", "text" => "Part one.", "annotations" => [first]},
        {"type" => "output_text", "text" => "Part two.", "annotations" => [second]},
      ],
    }.to_json)

    response = responses_wire_stream([
      ResponsesFoldFixtures.event("response.output_item.done", 1, {
        "output_index" => JSON::Any.new(0_i64),
        "item"         => message,
      }),
      ResponsesFoldFixtures.completed(2, [message], ResponsesFoldFixtures.usage(1, 1)),
    ])

    # The item's content parts publish into its one text part, and each part's
    # annotation list grows rather than replacing the one before it.
    response.choice.count(&.kind.text?).should eq(1)
    native = response.choice.first.native_item || raise "missing native message"
    native.should eq(message)
    annotations = native["content"].as_a.flat_map { |part| part["annotations"].as_a }
    annotations.size.should eq(2)
    annotations.map { |item| item["url"].as_s }.should eq(["https://a.example", "https://b.example"])
  end

  it "surfaces a held call's arguments and a closed reasoning block" do
    call = ResponsesFoldFixtures.function_call_item("fc_1", "call_1", "sum", "")
    reasoning = JSON.parse({
      "type"    => "reasoning",
      "id"      => "rs_1",
      "summary" => [{"type" => "summary_text", "text" => "step 1"}],
      "status"  => "completed",
    }.to_json)

    choices, _final = responses_wire_items([
      ResponsesFoldFixtures.event("response.output_item.added", 1, {
        "output_index" => JSON::Any.new(0_i64),
        "item"         => call,
      }),
      ResponsesFoldFixtures.event("response.function_call_arguments.delta", 2, {
        "item_id"      => JSON::Any.new("fc_1"),
        "output_index" => JSON::Any.new(0_i64),
        "delta"        => JSON::Any.new(%({"a":2})),
      }),
      ResponsesFoldFixtures.event("response.output_item.added", 3, {
        "output_index" => JSON::Any.new(1_i64),
        "item"         => reasoning,
      }),
      ResponsesFoldFixtures.event("response.output_item.done", 4, {
        "output_index" => JSON::Any.new(1_i64),
        "item"         => reasoning,
      }),
      ResponsesFoldFixtures.event("response.output_item.done", 5, {
        "output_index" => JSON::Any.new(0_i64),
        "item"         => call,
      }),
      ResponsesFoldFixtures.completed(6, [] of JSON::Any, ResponsesFoldFixtures.usage(1, 1)),
    ])

    # The v0.43 writer holds a call's fragments and states them once.
    deltas = choices.compact_map(&.event).select(&.event.arguments?)
    deltas.size.should eq(1)
    deltas.first.json.should eq(%({"a":2}))
    choices.any? { |choice| choice.event.try(&.content).try(&.tool_call).try(&.function.name) == "sum" }.should be_true

    # A closed reasoning part reaches the legacy surface as its whole block.
    blocks = choices.compact_map { |choice| choice.event.try(&.content).try(&.reasoning).try(&.content) }
    blocks.size.should eq(1)
    blocks.first.first.text.should eq("step 1")
  end
end
