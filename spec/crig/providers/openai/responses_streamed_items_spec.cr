require "../../../spec_helper"

# Upstream `responses_api/streaming/tests.rs`'s
# `several_messages_each_keep_their_phase_and_id`: a reply with several message
# items ends one text block per item, each carrying its own item's `phase` and
# `message_id` — streamed and unary alike. A single-message reply records no id
# (the assistant message's own id names it).
module Crig::Providers::OpenAI
  module StreamedItemsFixtures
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

    def self.model : ResponsesCompletionModel
      ResponsesCompletionModel.new(Client.new("test-key"), "gpt-5.3-codex")
    end

    # Every text block a streamed reply ends with, in order.
    def self.streamed_texts(events : Array(JSON::Any)) : Array(Crig::Completion::Text)
      raw_choices = model.parse_streaming_choices(body(events))
      response = Crig::StreamingCompletionResponse(
        Crig::Providers::OpenAI::ResponsesStreamingCompletionResponse,
      ).from_raw_choices(raw_choices)
      response.choice.to_a.select(&.kind.text?).compact_map(&.text)
    end

    # Every text block the unary decode of the same output ends with.
    def self.unary_texts(output : Array(JSON::Any)) : Array(Crig::Completion::Text)
      payload = CompletionResponsePayload.from_json(completed_body(output))
      payload.to_completion_response.choice.select(&.kind.text?).compact_map(&.text)
    end

    def self.completed_body(output : Array(JSON::Any)) : String
      JSON.parse({
        "id"         => "resp_1",
        "object"     => "response",
        "created_at" => 0,
        "status"     => "completed",
        "model"      => "gpt-5.3-codex",
        "usage"      => {"input_tokens" => 1, "output_tokens" => 1, "total_tokens" => 2},
        "output"     => output,
        "tools"      => [] of JSON::Any,
      }.to_json).to_json
    end

    def self.own_extras(text : Crig::Completion::Text) : JSON::Any?
      text.additional_params.try { |params| params["openai_responses"]? }
    end
  end

  describe ResponsesCompletionModel do
    describe "streamed message items (upstream #2639)" do
      it "ends one text block per message item, each with its own phase and id" do
        commentary = StreamedItemsFixtures.message("msg_1", "Let me think.", "commentary")
        answer = StreamedItemsFixtures.message("msg_2", "Apple.", "final_answer")
        events = [
          StreamedItemsFixtures.item_added(0, 1, commentary),
          StreamedItemsFixtures.text_delta("msg_1", 0, 0, 2, "Let me think."),
          StreamedItemsFixtures.item_done(0, 3, commentary),
          StreamedItemsFixtures.item_added(1, 4, answer),
          StreamedItemsFixtures.text_delta("msg_2", 1, 0, 5, "Apple."),
          StreamedItemsFixtures.item_done(1, 6, answer),
          StreamedItemsFixtures.completed_with(7, [commentary, answer]),
        ]

        texts = StreamedItemsFixtures.streamed_texts(events)
        texts.map(&.text).should eq(["Let me think.", "Apple."])
        texts.map { |text| StreamedItemsFixtures.own_extras(text) }.should eq([
          JSON.parse(%({"phase": "commentary", "message_id": "msg_1"})),
          JSON.parse(%({"phase": "final_answer", "message_id": "msg_2"})),
        ])

        # The unary decode of the same output carries the same facts.
        unary = StreamedItemsFixtures.unary_texts([commentary, answer])
        unary.map(&.text).should eq(texts.map(&.text))
        unary.map { |text| StreamedItemsFixtures.own_extras(text) }
          .should eq(texts.map { |text| StreamedItemsFixtures.own_extras(text) })
      end

      it "records no message id for a single message item" do
        only = StreamedItemsFixtures.message("msg_1", "Apple.", "final_answer")
        texts = StreamedItemsFixtures.streamed_texts([
          StreamedItemsFixtures.item_added(0, 1, only),
          StreamedItemsFixtures.text_delta("msg_1", 0, 0, 2, "Apple."),
          StreamedItemsFixtures.item_done(0, 3, only),
          StreamedItemsFixtures.completed_with(4, [only]),
        ])

        texts.size.should eq(1)
        StreamedItemsFixtures.own_extras(texts.first).should eq(JSON.parse(%({"phase": "final_answer"})))
      end
    end
  end
end
