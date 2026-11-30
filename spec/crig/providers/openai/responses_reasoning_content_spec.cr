require "../../../spec_helper"

# Pinned streaming.rs projects reasoning summary text, falling back to content.
# Native items retain raw text, signatures and ciphertext without flattening.
module Crig::Providers::OpenAI
  module ReasoningContentFixtures
    def self.sse(events : Array(JSON::Any)) : String
      events.map { |event| "data: #{event.to_json}\n\n" }.join
    end

    def self.reasoning_item(
      id : String,
      summary : Array(String),
      content : Array(String),
      encrypted : String? = nil,
      signature : String? = nil,
    ) : JSON::Any
      fields = {
        "type"    => JSON::Any.new("reasoning"),
        "id"      => JSON::Any.new(id),
        "summary" => JSON::Any.new(summary.map { |text| JSON.parse(%({"type":"summary_text","text":#{text.to_json}})) }),
        "content" => JSON::Any.new(content.map { |text| JSON.parse(%({"type":"reasoning_text","text":#{text.to_json}})) }),
        "status"  => JSON::Any.new("completed"),
      }
      fields["encrypted_content"] = JSON::Any.new(encrypted) if encrypted
      fields["signature"] = JSON::Any.new(signature) if signature
      JSON.parse(fields.to_json)
    end

    def self.completed(output : Array(JSON::Any)) : JSON::Any
      JSON.parse({
        "type"            => "response.completed",
        "sequence_number" => 90,
        "response"        => {
          "id"         => "resp_1",
          "object"     => "response",
          "created_at" => 1,
          "status"     => "completed",
          "model"      => "gpt-4o",
          "usage"      => {"input_tokens" => 1, "output_tokens" => 1, "total_tokens" => 2},
          "output"     => output,
          "tools"      => [] of JSON::Any,
        },
      }.to_json)
    end

    def self.model : ResponsesCompletionModel
      ResponsesCompletionModel.new(Client.new("test-key"), "gpt-4o")
    end

    # The reasoning parts a streamed reply ends with.
    def self.streamed_reasoning(output : Array(JSON::Any)) : Array(Crig::Completion::Reasoning)
      events = [
        JSON.parse({
          "type"            => "response.output_item.done",
          "output_index"    => 0,
          "sequence_number" => 1,
          "item"            => output.first,
        }.to_json),
        completed(output),
      ]
      responses_wire_fold(events).choice.to_a.compact_map(&.reasoning)
    end

    # The reasoning parts the unary decode of the same output ends with.
    def self.unary_reasoning(output : Array(JSON::Any)) : Array(Crig::Completion::Reasoning)
      ResponsesNativeHistory.raw_body(completed(output)["response"].to_json).choice.compact_map(&.reasoning)
    end
  end

  describe ResponsesCompletionModel do
    describe "a reasoning item's visible text (upstream #2636)" do
      it "folds the item's reasoning_text content into the reasoning part" do
        output = [ReasoningContentFixtures.reasoning_item("rs_text_1", [] of String, ["visible reasoning"])]
        streamed = ReasoningContentFixtures.streamed_reasoning(output)

        streamed.size.should eq(1)
        streamed.first.native.try(&.item["id"].as_s).should eq("rs_text_1")
        streamed.first.content.should eq([Crig::Completion::ReasoningContent.text("visible reasoning")])

        # The unary decode of the same item agrees.
        ReasoningContentFixtures.unary_reasoning(output).should eq(streamed)
      end

      it "joins canonical reasoning paragraphs and preserves the native signature" do
        output = [ReasoningContentFixtures.reasoning_item("rs_1", [] of String, ["a", "b"], signature: "sig")]
        streamed = ReasoningContentFixtures.streamed_reasoning(output).first

        streamed.text.should eq("a\n\nb")
        streamed.native.try(&.item).should eq(output.first)
        streamed.native.try(&.item["signature"].as_s).should eq("sig")
        ReasoningContentFixtures.unary_reasoning(output).first.should eq(streamed)
      end

      it "projects the summary and preserves raw text and ciphertext in its native item" do
        output = [
          ReasoningContentFixtures.reasoning_item(
            "rs_1", ["a summary"], ["the text"], encrypted: "opaque"),
        ]
        streamed = ReasoningContentFixtures.streamed_reasoning(output).first

        streamed.text.should eq("a summary")
        streamed.native.try(&.item).should eq(output.first)
        streamed.native.try(&.item["encrypted_content"].as_s).should eq("opaque")
        ReasoningContentFixtures.unary_reasoning(output).first.should eq(streamed)
      end
    end
  end
end
