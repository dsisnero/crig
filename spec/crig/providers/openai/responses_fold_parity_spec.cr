require "../../../spec_helper"

# Upstream `providers/openai/responses_api/wire/tests.rs`'s
# `a_unary_body_and_the_stream_of_the_same_turn_fold_alike`: a recorded stream
# of one turn and that same turn's unary body — the response object its
# `response.completed` event restates — fold to one answer. The unary body is
# derived from the stream, exactly as upstream derives it, so the two decoders
# see one turn.
describe Crig::Providers::OpenAI::ResponsesCompletionModel do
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

      unary = ResponsesFoldFixtures.model_folded_unary(ResponsesFoldFixtures.terminal_body(events))
      streamed = ResponsesFoldFixtures.model_folded_stream(events)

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

      unary = ResponsesFoldFixtures.model_folded_unary(ResponsesFoldFixtures.terminal_body(events))
      streamed = ResponsesFoldFixtures.model_folded_stream(events)

      streamed.choice.map(&.kind).should eq(unary.choice.map(&.kind))
      streamed.choice.first.kind.tool_call?.should be_true
      streamed.choice.first.tool_call.try(&.function.name).should eq("lookup")
      # Both decoders agree on the call, argument bytes included.
      streamed.choice.first.tool_call.try(&.function.arguments)
        .should eq(unary.choice.first.tool_call.try(&.function.arguments))
      streamed.choice.first.tool_call.try(&.provider).try(&.call_id).should eq(unary.choice.first.tool_call.try(&.provider).try(&.call_id))
      streamed.usage.should eq(unary.usage)
      streamed.response_id.should eq(unary.response_id)
    end
  end
end
