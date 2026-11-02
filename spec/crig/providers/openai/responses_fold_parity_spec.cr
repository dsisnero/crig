require "../../../spec_helper"

# Upstream `providers/openai/responses_api/wire/tests.rs`'s
# `a_unary_body_and_the_stream_of_the_same_turn_fold_alike`: a recorded stream
# of one turn and that same turn's unary body — the response object its
# `response.completed` event restates — fold to one answer. The unary body is
# derived from the stream, exactly as upstream derives it, so the two decoders
# see one turn.
module Crig::Providers::OpenAI
  module ResponsesFoldFixtures
    def self.sse(events : Array(JSON::Any)) : String
      events.map { |event| "data: #{event.to_json}\n\n" }.join
    end

    # The unary body of a streamed turn: the `response` object its terminal
    # event restates, which is the shape the unary endpoint answers with.
    def self.terminal_body(events : Array(JSON::Any)) : String
      terminal = events.reverse.find do |event|
        ["response.completed", "response.incomplete"].includes?(event["type"]?.try(&.as_s?))
      end || raise "the stream ends with a terminal event"
      terminal["response"].to_json
    end

    def self.model : ResponsesCompletionModel
      ResponsesCompletionModel.new(Client.new("test-key"), "gpt-4o")
    end

    # Fold the unary body, as `Model#call` does.
    def self.folded_unary(body : String) : Crig::Completion::CompletionResponse(JSON::Any)
      CompletionResponsePayload.from_json(body).to_completion_response
    end

    # Fold the stream, as `Model#stream` does, and keep the turn it ends with.
    def self.folded_stream(events : Array(JSON::Any)) : Crig::Completion::CompletionResponse(JSON::Any)
      model.completion_from_sse(sse(events))
    end

    def self.usage(input : Int64, output : Int64) : JSON::Any
      JSON.parse({"input_tokens" => input, "output_tokens" => output, "total_tokens" => input + output}.to_json)
    end

    def self.completed(sequence : Int64, output : Array(JSON::Any), usage : JSON::Any) : JSON::Any
      JSON.parse({
        "type"            => "response.completed",
        "sequence_number" => sequence,
        "response"        => {
          "id"         => "resp_1",
          "object"     => "response",
          "created_at" => 1,
          "status"     => "completed",
          "model"      => "gpt-4o",
          "usage"      => usage,
          "output"     => output,
          "tools"      => [] of JSON::Any,
        },
      }.to_json)
    end

    def self.message_item(id : String, text : String, status : String = "completed") : JSON::Any
      JSON.parse({
        "type"    => "message",
        "id"      => id,
        "status"  => status,
        "role"    => "assistant",
        "content" => [
          {"type" => "output_text", "annotations" => [] of JSON::Any, "text" => text},
        ],
      }.to_json)
    end

    def self.function_call_item(id : String, call_id : String, name : String, arguments : String) : JSON::Any
      JSON.parse({
        "type"      => "function_call",
        "id"        => id,
        "call_id"   => call_id,
        "name"      => name,
        "arguments" => arguments,
        "status"    => "completed",
      }.to_json)
    end

    def self.event(type : String, sequence : Int64, fields : Hash(String, JSON::Any) = {} of String => JSON::Any) : JSON::Any
      value = {"type" => JSON::Any.new(type), "sequence_number" => JSON::Any.new(sequence)}
      fields.each { |key, field| value[key] = field }
      JSON.parse(value.to_json)
    end
  end

  describe ResponsesCompletionModel do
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

        unary = ResponsesFoldFixtures.folded_unary(ResponsesFoldFixtures.terminal_body(events))
        streamed = ResponsesFoldFixtures.folded_stream(events)

        streamed.choice.should eq(unary.choice)
        streamed.choice.first.text.try(&.text).should eq("Hi there")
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

        unary = ResponsesFoldFixtures.folded_unary(ResponsesFoldFixtures.terminal_body(events))
        streamed = ResponsesFoldFixtures.folded_stream(events)

        streamed.choice.map(&.kind).should eq(unary.choice.map(&.kind))
        streamed.choice.first.kind.tool_call?.should be_true
        streamed.choice.first.tool_call.try(&.function.name).should eq("lookup")
        # Both decoders agree on the call, argument bytes included.
        streamed.choice.first.tool_call.try(&.function.arguments)
          .should eq(unary.choice.first.tool_call.try(&.function.arguments))
        streamed.choice.first.tool_call.try(&.call_id).should eq(unary.choice.first.tool_call.try(&.call_id))
        streamed.usage.should eq(unary.usage)
        streamed.response_id.should eq(unary.response_id)
      end
    end
  end
end
