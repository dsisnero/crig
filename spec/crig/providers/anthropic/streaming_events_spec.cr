require "../../../spec_helper"

module Crig::Providers::Anthropic
  describe StreamingEvent do
    it "treats a null message start body as a known no-op" do
      event = StreamingEvent.from_json_value(JSON.parse(%({"type":"message_start","message":null})))

      event.kind.message_start?.should be_true
      event.message.should be_nil
    end
  end
end
