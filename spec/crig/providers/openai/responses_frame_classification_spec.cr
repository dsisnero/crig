require "../../../spec_helper"

# Upstream `providers/openai/responses_api/streaming/tests.rs`: a known terminal
# event with a data-level defect (a malformed `usage`) is a *corrupt frame*, not
# silent truncation — the error ends the reply. An invented event type, on the
# other hand, stays skippable for forward compatibility, and a later genuine
# terminal still ends the reply.
module Crig::Providers::OpenAI
  module FrameClassificationFixtures
    def self.model : ResponsesCompletionModel
      ResponsesCompletionModel.new(Client.new("test-key"), "gpt-4o")
    end

    def self.body(events : Array(JSON::Any)) : String
      events.map { |event| "data: #{event.to_json}\n\n" }.join
    end

    def self.completed(sequence : Int64, usage : JSON::Any) : JSON::Any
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
          "output"     => [
            {
              "type"    => "message",
              "id"      => "msg_1",
              "status"  => "completed",
              "role"    => "assistant",
              "content" => [{"type" => "output_text", "annotations" => [] of JSON::Any, "text" => "hi"}],
            },
          ],
          "tools" => [] of JSON::Any,
        },
      }.to_json)
    end

    def self.usage : JSON::Any
      JSON.parse(%({"input_tokens":1,"output_tokens":1,"total_tokens":2}))
    end
  end

  describe ResponsesCompletionModel do
    describe "stream frame classification (upstream #2258 F8)" do
      it "ends the reply on a known terminal with a malformed usage" do
        corrupt = FrameClassificationFixtures.completed(1, JSON.parse(%("banana")))

        error = expect_raises(Crig::Completion::CompletionError) do
          FrameClassificationFixtures.model.parse_streaming_choices(
            FrameClassificationFixtures.body([corrupt]))
        end

        # A data-level defect, not silent truncation: the frame is JSON-shaped
        # but its payload is wrong.
        error.kind.json_error?.should be_true
      end

      it "skips an invented event type and finishes on the genuine terminal" do
        unknown = JSON.parse(%({"type":"response.rocket_launch","payload":{"count":3}}))
        terminal = FrameClassificationFixtures.completed(2, FrameClassificationFixtures.usage)

        choices = FrameClassificationFixtures.model.parse_streaming_choices(
          FrameClassificationFixtures.body([unknown, terminal]))

        final = choices.compact_map(&.final_response).last?
        final.should_not be_nil
        final.as(ResponsesStreamingCompletionResponse).usage.total_tokens.should eq(2)
        choices.compact_map { |choice| choice.kind.message? ? choice.message : nil }.join.should eq("hi")
      end
    end
  end
end
