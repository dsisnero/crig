require "../../../spec_helper"

module Crig::Providers::Anthropic
  describe StreamingEvent do
    it "treats a null message start body as a known no-op" do
      event = StreamingEvent.from_json_value(JSON.parse(%({"type":"message_start","message":null})))

      event.kind.message_start?.should be_true
      event.message.should be_nil
    end

    it "models top-level provider error envelopes" do
      event = StreamingEvent.from_json_value(JSON.parse(%({"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}})))

      event.kind.error?.should be_true
      event.error.not_nil!["type"].as_s.should eq("overloaded_error")
      event.error.not_nil!["message"].as_s.should eq("Overloaded")
    end
  end
end
