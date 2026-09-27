require "../../../spec_helper"

module Crig::Providers::Anthropic
  describe "finish reason mapping" do
    it "maps Anthropic stop-sequence and refusal terminals for streaming" do
      Anthropic.finish_reason_from_stop_reason("stop_sequence").not_nil!.kind.stop?.should be_true
      Anthropic.finish_reason_from_stop_reason("refusal").not_nil!.kind.content_filter?.should be_true
      Anthropic.finish_reason_from_stop_reason(nil).should be_nil
    end
  end
end
