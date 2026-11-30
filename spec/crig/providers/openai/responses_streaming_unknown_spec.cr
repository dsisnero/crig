require "../../../spec_helper"
require "../../../support/responses_wire_fold"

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

    # The reply's unmodeled items, as the wire hands them to the consumer.
    def self.opaque_items(events : Array(JSON::Any)) : Array(JSON::Any)
      frames = events.map { |event| Crig::HttpClient::WireFrame.text(event.to_json) }
      wire = Crig::Providers::OpenAI::OpenAIConfig
        .with_key(Crig::Providers::OpenAI::Wire::Dialects::CHATGPT, "test-key")
        .responses("gpt-5.3-codex")
      stream = Crig::Driver::Model.new(wire, WireSpecStreamTransport.new(frames))
        .stream(responses_wire_request)
      payloads = [] of JSON::Any
      while item = stream.next_item
        if opaque = item.event.try(&.content).try(&.opaque)
          payloads << opaque.item
        end
      end
      payloads
    end

    def self.opaque_item(events : Array(JSON::Any)) : JSON::Any?
      opaque_items(events).first?
    end
  end

  describe ResponsesCompletionModel do
    describe "streamed unknown output items (upstream #2532)" do
      it "surfaces an unmodeled output item as an opaque native block" do
        item = JSON.parse(%({
          "type":"web_search_call",
          "id":"ws_001",
          "status":"completed",
          "action":{"type":"search","queries":["rig framework"]}
        }))

        payload = ResponsesUnknownFixtures.opaque_item([
          ResponsesUnknownFixtures.item_done(0, 1, item),
          ResponsesUnknownFixtures.completed_with(2, [item]),
        ])

        payload.should eq(item)
      end

      it "surfaces a compaction output item as an opaque native block with its tag restored" do
        item = JSON.parse(%({"type":"compaction","id":"cmp_1","encrypted_content":"opaque"}))

        payload = ResponsesUnknownFixtures.opaque_item([
          ResponsesUnknownFixtures.item_done(0, 1, item),
          ResponsesUnknownFixtures.completed_with(2, [item]),
        ])

        payload.should eq(item)
      end
    end
  end
end
