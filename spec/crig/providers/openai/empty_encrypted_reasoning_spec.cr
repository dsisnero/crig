require "../../../spec_helper"

module Crig::Providers::OpenAI
  describe "empty encrypted reasoning" do
    it "non-streaming: omits empty encrypted content" do
      reasoning = OutputReasoning.from_json(%({"id":"r_01","summary":[],"encrypted_content":""}))
      content = reasoning.to_completion_content
      # Should have no reasoning content because encrypted is empty
      content.reasoning.should be_truthy
      content.reasoning.try { |r| r.content.size.should eq(0) }
    end

    it "non-streaming: preserves non-empty encrypted content" do
      reasoning = OutputReasoning.from_json(%({"id":"r_01","summary":[],"encrypted_content":"encrypted-data"}))
      content = reasoning.to_completion_content
      content.reasoning.should be_truthy
      content.reasoning.try { |r| r.content.size.should eq(1) }
    end

    it "non-streaming: includes summary even when encrypted is empty" do
      reasoning = OutputReasoning.from_json(%({"id":"r_01","summary":[{"text":"step 1"}],"encrypted_content":""}))
      content = reasoning.to_completion_content
      content.reasoning.should be_truthy
      content.reasoning.try { |r| r.content.size.should eq(1) }
      content.reasoning.try { |r| r.content.first.kind.summary?.should be_true }
    end

    it "serializes absent reasoning optionals as explicit nulls" do
      output = Output.new(Output::Kind::Reasoning, reasoning: OutputReasoning.new("r_01", [] of ReasoningSummary))
      json = output.to_json_value
      json["encrypted_content"].raw.should be_nil
      json.as_h.has_key?("encrypted_content").should be_true
      json.as_h.has_key?("status").should be_true
    end

    # upstream `reasoning_done_item_without_encrypted_emits_summary_only`: a done
    # item that carries no encrypted content at all still restates its summary,
    # and nothing else.
    it "emits a summary-only reasoning when the item carries no encrypted content" do
      reasoning = OutputReasoning.from_json(
        %({"id":"rs_2","summary":[{"type":"summary_text","text":"only summary"}]}),
      )

      value = reasoning.to_completion_content.reasoning || raise "the reply carries reasoning"
      value.id.should eq("rs_2")
      value.content.size.should eq(1)
      value.content.first.kind.summary?.should be_true
      value.content.first.summary.should eq("only summary")
    end
  end
end
