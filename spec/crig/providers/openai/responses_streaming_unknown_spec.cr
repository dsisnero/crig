require "../../../spec_helper"

module Crig::Providers::OpenAI
  # Drives the Responses streaming decoder with a minimal SSE body, mirroring
  # upstream `responses_api/streaming/tests.rs` unknown-output and compaction
  # cases.
  module ResponsesUnknownFixtures
    def self.body(events : Array(JSON::Any)) : String
      events.map { |event| "data: #{event.to_json}\n\n" }.join
    end

    def self.item_done(output_index : Int64, sequence : Int64, item : JSON::Any) : JSON::Any
      JSON.parse({
        "type"            => "response.output_item.done",
        "output_index"    => output_index,
        "sequence_number" => sequence,
        "item"            => item,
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

    def self.raw_choices(events : Array(JSON::Any)) : Array(RawStreamingChoice(ResponsesStreamingCompletionResponse))
      model = ResponsesCompletionModel.new(Client.new("test-key"), "gpt-5.3-codex")
      model.parse_streaming_choices(body(events))
    end

    def self.unknown_payload(events : Array(JSON::Any)) : JSON::Any?
      raw_choices(events).find(&.kind.unknown?).try(&.unknown)
    end
  end

  describe ResponsesCompletionModel do
    describe "streamed unknown output items (upstream #2532)" do
      it "surfaces an unmodeled output item as a raw unknown choice" do
        item = JSON.parse(%({
          "type":"web_search_call",
          "id":"ws_001",
          "status":"completed",
          "action":{"type":"search","queries":["rig framework"]}
        }))

        payload = ResponsesUnknownFixtures.unknown_payload([
          ResponsesUnknownFixtures.item_done(0, 1, item),
          ResponsesUnknownFixtures.completed_with(2, [item]),
        ])

        payload.should eq(item)
      end

      it "surfaces a compaction output item as a raw unknown choice with its tag restored" do
        item = JSON.parse(%({"type":"compaction","id":"cmp_1","encrypted_content":"opaque"}))

        payload = ResponsesUnknownFixtures.unknown_payload([
          ResponsesUnknownFixtures.item_done(0, 1, item),
          ResponsesUnknownFixtures.completed_with(2, [item]),
        ])

        payload.should eq(item)
      end
    end
  end
end
