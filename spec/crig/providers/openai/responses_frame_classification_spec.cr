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
      it "keeps a terminal with retyped usage while leaving its counters unreported" do
        corrupt = FrameClassificationFixtures.completed(1, JSON.parse(%("banana")))

        response = responses_wire_fold([corrupt])
        response.finish_reason.try(&.kind.stop?).should be_true
        response.usage.input_tokens.should be_nil
        response.usage.output_tokens.should be_nil
        response.usage.total_tokens.should be_nil
        response.raw_response["usage"].as_s.should eq("banana")
      end

      it "skips an invented event type and finishes on the genuine terminal" do
        unknown = JSON.parse(%({"type":"response.rocket_launch","payload":{"count":3}}))
        terminal = FrameClassificationFixtures.completed(2, FrameClassificationFixtures.usage)

        choices, final = responses_wire_items([unknown, terminal])

        final.should_not be_nil
        final.not_nil!.usage.total_tokens.should eq(2)
        choices.compact_map { |choice| choice.event.try { |event| event.text if event.event.text? } }.join.should eq("hi")
      end
    end
  end
end
