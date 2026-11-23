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

      unknowns = [] of Crig::Streaming::UnknownPayload
      while streamed = stream.next_item
        if unknown = streamed.unknown
          unknowns << unknown
        end
      end

      unknowns.map(&.value).should eq([item])
    end
  end

  describe "reasoning (upstream #2580, #2636)" do
    it "repairs an envelope-less replay frame and keeps one reasoning part" do
      # The codex gateway's replayed frames omit their envelope bookkeeping;
      # the contract repairs them rather than failing the reply.
      events = [
        JSON.parse(%({"type":"response.reasoning_summary_text.delta","summary_index":0,"sequence_number":1,"delta":"thinking"})),
        JSON.parse(%({"type":"response.output_item.done","sequence_number":2,"item":{"type":"reasoning","id":"rs_1","summary":[{"type":"summary_text","text":"thinking, complete"}],"status":"completed"}})),
        JSON.parse(%({"type":"response.completed","sequence_number":3,"response":{"id":"resp_1","object":"response","created_at":1,"status":"completed","model":"gpt-4o","usage":{"input_tokens":1,"output_tokens":1,"total_tokens":2},"output":[],"tools":[]}})),
      ]

      response = responses_wire_stream(
        events, Crig::Providers::OpenAI::Wire::ResponsesContract::Codex)

      reasoning = response.choice.first.reasoning
      reasoning.should_not be_nil
      reasoning.try(&.id).should eq("rs_1")
      reasoning.try(&.content.map(&.summary)).should eq(["thinking, complete"])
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
      reasoning.try(&.id).should eq("rs_1")
      reasoning.try(&.content.compact_map(&.text)).should eq(["thinking"])
    end
  end
end
