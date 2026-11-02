require "../../../spec_helper"

# Upstream `providers/openai/responses_api/streaming/tests.rs`'s
# `reasoning_output_item_done_emits_reasoning_text_content` and the fold's
# `reasoning_content_blocks` order: a reasoning item states its visible text in
# `content` (`reasoning_text` blocks), not only in `summary`, and the upstream's
# `signature` signs that text — the last block, or an empty one when the item
# carries no text. Both folds build the same blocks, in summary, text,
# signature, encrypted order.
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
      choices = model.parse_streaming_choices(sse(events))
      response = Crig::StreamingCompletionResponse(
        Crig::Providers::OpenAI::ResponsesStreamingCompletionResponse,
      ).from_raw_choices(choices)
      response.choice.to_a.compact_map(&.reasoning)
    end

    # The reasoning parts the unary decode of the same output ends with.
    def self.unary_reasoning(output : Array(JSON::Any)) : Array(Crig::Completion::Reasoning)
      payload = CompletionResponsePayload.from_json(completed(output)["response"].to_json)
      payload.to_completion_response.choice.compact_map(&.reasoning)
    end
  end

  describe ResponsesCompletionModel do
    describe "a reasoning item's visible text (upstream #2636)" do
      it "folds the item's reasoning_text content into the reasoning part" do
        output = [ReasoningContentFixtures.reasoning_item("rs_text_1", [] of String, ["visible reasoning"])]
        streamed = ReasoningContentFixtures.streamed_reasoning(output)

        streamed.size.should eq(1)
        streamed.first.id.should eq("rs_text_1")
        streamed.first.content.should eq([Crig::Completion::ReasoningContent.text("visible reasoning")])

        # The unary decode of the same item agrees.
        ReasoningContentFixtures.unary_reasoning(output).should eq(streamed)
      end

      it "signs the last text block" do
        output = [ReasoningContentFixtures.reasoning_item("rs_1", [] of String, ["a", "b"], signature: "sig")]
        streamed = ReasoningContentFixtures.streamed_reasoning(output).first

        streamed.content.should eq([
          Crig::Completion::ReasoningContent.text("a"),
          Crig::Completion::ReasoningContent.text("b", "sig"),
        ])
        ReasoningContentFixtures.unary_reasoning(output).first.should eq(streamed)
      end

      it "keeps summary, text and encrypted content in that order" do
        output = [
          ReasoningContentFixtures.reasoning_item(
            "rs_1", ["a summary"], ["the text"], encrypted: "opaque"),
        ]
        streamed = ReasoningContentFixtures.streamed_reasoning(output).first

        streamed.content.should eq([
          Crig::Completion::ReasoningContent.summary("a summary"),
          Crig::Completion::ReasoningContent.text("the text"),
          Crig::Completion::ReasoningContent.encrypted("opaque"),
        ])
        ReasoningContentFixtures.unary_reasoning(output).first.should eq(streamed)
      end
    end
  end
end
