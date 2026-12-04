require "../../../spec_helper"

module Crig::Providers::OpenAI
  describe "empty encrypted reasoning" do
    it "non-streaming: an item with no summary and empty ciphertext is redacted reasoning" do
      reasoning = OutputReasoning.from_json(%({"id":"r_01","summary":[],"encrypted_content":""}))
      content = reasoning.to_completion_content
      content.reasoning.not_nil!.text.should eq("")
      content.reasoning.not_nil!.redacted?.should be_true
    end

    it "non-streaming: preserves non-empty encrypted content in the provider item" do
      reasoning = OutputReasoning.from_json(%({"id":"r_01","summary":[],"encrypted_content":"encrypted-data"}))
      content = reasoning.to_completion_content
      content.reasoning.not_nil!.text.should eq("")
      content.native_item.not_nil!["encrypted_content"].should eq("encrypted-data")
    end

    it "non-streaming: includes a summary as the reasoning text" do
      reasoning = OutputReasoning.from_json(%({"id":"r_01","summary":[{"text":"step 1"}],"encrypted_content":""}))
      content = reasoning.to_completion_content
      content.reasoning.not_nil!.text.should eq("step 1")
      content.reasoning.not_nil!.redacted?.should be_false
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

      block = reasoning.to_completion_content
      value = block.reasoning || raise "the reply carries reasoning"
      value.text.should eq("only summary")
      block.native_item.not_nil!["id"].as_s.should eq("rs_2")
    end
  end
end
