require "../../../spec_helper"

# Ported from `providers/openai/responses_api/tests.rs`
# (`a_signature_only_reasoning_item_round_trips_without_text` and
# `the_last_text_signature_is_the_items`, upstream #2269/#2532): the Responses
# input reasoning item carries the reasoning's text as `reasoning_text` content
# and the last text signature, and a signature-only block replays without any
# content.
private def openai_reasoning_with(
  text_blocks : Array(Tuple(String, String?)),
  summaries : Array(String) = [] of String,
) : Crig::Completion::Reasoning
  blocks = text_blocks.map { |(text, signature)| Crig::Completion::ReasoningContent.text(text, signature) }
  blocks += summaries.map { |text| Crig::Completion::ReasoningContent.summary(text) }
  Crig::Completion::Reasoning.new(blocks, "rs_1")
end

describe Crig::Providers::OpenAI::OpenAIReasoning do
  it "round-trips a signature-only reasoning item without text" do
    [[] of String, ["a summary"] of String].each do |summaries|
      reasoning = openai_reasoning_with([{"", "signed"}], summaries)
      item = Crig::Providers::OpenAI::OpenAIReasoning.from_core(reasoning).not_nil!

      item.signature.should eq("signed")
      item.content.should be_empty
      item.to_json_value.as_h.has_key?("content").should be_false
    end
  end

  it "replays the last text signature and the text blocks" do
    reasoning = openai_reasoning_with([{"first", "early"}, {"second", "final"}])
    item = Crig::Providers::OpenAI::OpenAIReasoning.from_core(reasoning).not_nil!

    item.signature.should eq("final")
    item.content.should eq(["first", "second"])
    item.to_json_value["content"].as_a.first["type"].as_s.should eq("reasoning_text")
  end
end
