require "../../../spec_helper"

# Upstream `responses_api/streaming/tests.rs`'s
# `phase_follows_the_output_slot_when_delta_ids_differ`: a gateway may name a
# message's deltas with ids its item events do not use, so the item's `phase`
# is tied to its text by the output slot they share. A single-message reply
# records no `message_id` on the text (`streamed_and_unary_text_carry_equal_phase`).
module Crig::Providers::OpenAI
  module PhaseSlotFixtures
    def self.body(events : Array(JSON::Any)) : String
      events.map { |event| "data: #{event.to_json}\n\n" }.join
    end

    def self.item_added(output_index : Int64, sequence : Int64, item : JSON::Any) : JSON::Any
      JSON.parse({
        "type"            => "response.output_item.added",
        "output_index"    => output_index,
        "sequence_number" => sequence,
        "item"            => item,
      }.to_json)
    end

    def self.item_done(output_index : Int64, sequence : Int64, item : JSON::Any) : JSON::Any
      JSON.parse({
        "type"            => "response.output_item.done",
        "output_index"    => output_index,
        "sequence_number" => sequence,
        "item"            => item,
      }.to_json)
    end

    def self.text_delta(item_id : String, output_index : Int64, content_index : Int64, sequence : Int64, delta : String) : JSON::Any
      JSON.parse({
        "type"            => "response.output_text.delta",
        "item_id"         => item_id,
        "output_index"    => output_index,
        "content_index"   => content_index,
        "sequence_number" => sequence,
        "delta"           => delta,
      }.to_json)
    end

    def self.completed_with(sequence : Int64, output : Array(JSON::Any)) : JSON::Any
      JSON.parse({
        "type"            => "response.completed",
        "sequence_number" => sequence,
        "response"        => {
          "id"         => "resp_1",
          "object"     => "response",
          "created_at" => 0,
          "status"     => "completed",
          "model"      => "gpt-5.3-codex",
          "usage"      => {"input_tokens" => 1, "output_tokens" => 1, "total_tokens" => 2},
          "output"     => output,
          "tools"      => [] of JSON::Any,
        },
      }.to_json)
    end

    def self.message(id : String, text : String, phase : String? = nil) : JSON::Any
      fields = {
        "type"    => JSON::Any.new("message"),
        "id"      => JSON::Any.new(id),
        "role"    => JSON::Any.new("assistant"),
        "status"  => JSON::Any.new("completed"),
        "content" => JSON::Any.new([
          JSON.parse(%({"type":"output_text","text":#{text.to_json},"annotations":[]})),
        ]),
      }
      fields["phase"] = JSON::Any.new(phase) if phase
      JSON.parse(fields.to_json)
    end

    def self.streamed_text(events : Array(JSON::Any)) : Crig::Completion::Text?
      model = ResponsesCompletionModel.new(Client.new("test-key"), "gpt-5.3-codex")
      raw_choices = model.parse_streaming_choices(body(events))
      response = Crig::StreamingCompletionResponse(
        Crig::Providers::OpenAI::ResponsesStreamingCompletionResponse,
      ).from_raw_choices(raw_choices)
      text_items = response.choice.to_a.select(&.kind.text?)
      text_items.size.should eq(1)
      text_items.first.text
    end

    def self.own_extras(text : Crig::Completion::Text?) : JSON::Any?
      text.try(&.additional_params).try { |params| params["openai_responses"]? }
    end
  end

  describe ResponsesCompletionModel do
    describe "streamed message phase by output slot (upstream #2639)" do
      it "keeps the phase when a message's deltas use another id than its item events" do
        message = PhaseSlotFixtures.message("msg_1", "Hello.", "final_answer")
        text = PhaseSlotFixtures.streamed_text([
          PhaseSlotFixtures.item_added(0, 1, message),
          PhaseSlotFixtures.text_delta("item_a", 0, 0, 2, "Hello."),
          PhaseSlotFixtures.item_done(0, 3, message),
          PhaseSlotFixtures.completed_with(4, [message]),
        ])

        text.try(&.text).should eq("Hello.")
        # The slot ties the text to its item, so the phase still lands — and a
        # single-message reply records no id.
        PhaseSlotFixtures.own_extras(text).should eq(JSON.parse(%({"phase": "final_answer"})))
      end

      it "keeps the phase when only the terminal restates the item" do
        # No `output_item.done`: the phase and extras come from the terminal,
        # and the item's own `output_item.added` slot ties it to the text its
        # deltas built — at its real slot, not the terminal array's position.
        message = PhaseSlotFixtures.message("msg_2", "Bye.", "commentary")
        text = PhaseSlotFixtures.streamed_text([
          PhaseSlotFixtures.item_added(1, 0, message),
          PhaseSlotFixtures.text_delta("item_b", 1, 0, 1, "Bye."),
          PhaseSlotFixtures.completed_with(2, [message]),
        ])

        text.try(&.text).should eq("Bye.")
        PhaseSlotFixtures.own_extras(text).should eq(JSON.parse(%({"phase": "commentary"})))
      end
    end
  end
end
