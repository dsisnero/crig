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
) : {Crig::Completion::Reasoning, JSON::Any}
  text = text_blocks.map(&.[0]).reject(&.empty?).join
  signature = text_blocks.compact_map(&.[1]).last?
  item = {
    "type"    => JSON::Any.new("reasoning"),
    "id"      => JSON::Any.new("rs_1"),
    "summary" => JSON::Any.new(summaries.map { |summary| JSON::Any.new({"type" => JSON::Any.new("summary_text"), "text" => JSON::Any.new(summary)}) }),
    "content" => JSON::Any.new(text_blocks.reject { |(block, _)| block.empty? }.map { |(block, _)| JSON::Any.new({"type" => JSON::Any.new("reasoning_text"), "text" => JSON::Any.new(block)}) }),
  } of String => JSON::Any
  item["signature"] = JSON::Any.new(signature) if signature
  {Crig::Completion::Reasoning.new(text), JSON::Any.new(item)}
end

describe Crig::Providers::OpenAI::OpenAIReasoning do
  it "round-trips a signature-only reasoning item without text" do
    [[] of String, ["a summary"] of String].each do |summaries|
      reasoning, item = openai_reasoning_with([{"", "signed"}], summaries)
      wire = Crig::Providers::OpenAI::OpenAIReasoning.from_core(reasoning, item).not_nil!

      wire.signature.should eq("signed")
      wire.content.should be_empty
      wire.to_json_value.as_h.has_key?("content").should be_false
    end
  end

  it "replays the last text signature and the text blocks" do
    reasoning, item = openai_reasoning_with([{"first", "early"}, {"second", "final"}])
    wire = Crig::Providers::OpenAI::OpenAIReasoning.from_core(reasoning, item).not_nil!

    wire.signature.should eq("final")
    wire.content.should eq(["first", "second"])
    wire.to_json_value["content"].as_a.first["type"].as_s.should eq("reasoning_text")
  end
end
