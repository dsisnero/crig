require "../../../spec_helper"

module Crig::Providers::OpenAI
  describe Output do
    it "round-trips a compaction output item verbatim" do
      wire = JSON.parse(%({
        "type":"compaction",
        "id":"cmp_123",
        "encrypted_content":"opaque-bytes",
        "status":"completed",
        "future_field":{"nested":[1,2,3]}
      }))

      output = Output.from_json_value(wire)

      output.kind.compaction?.should be_true
      fields = output.compaction.not_nil!
      fields["id"].as_s.should eq("cmp_123")
      fields.as_h.has_key?("type").should be_false
      output.to_json_value.should eq(wire)
    end
  end

  describe InputItem do
    it "round-trips a compaction input item verbatim" do
      wire = JSON.parse(%({
        "type":"compaction",
        "id":"cmp_123",
        "encrypted_content":"opaque-bytes"
      }))

      item = InputItem.from_json_value(wire)

      item.input.kind.compaction?.should be_true
      item.to_json_value.should eq(wire)
    end
  end

  describe CompletionResponsePayload do
    it "decodes a compacted window with every item typed" do
      payload = CompletionResponsePayload.from_json(%({
        "id":"resp_1","object":"response","created_at":0,"status":"completed","model":"gpt-5.3-codex",
        "output":[
          {"type":"compaction","id":"cmp_1","encrypted_content":"..."},
          {"type":"message","id":"msg_1","role":"assistant","status":"completed",
           "content":[{"type":"output_text","text":"hi","annotations":[]}]},
          {"type":"function_call","id":"fc_1","call_id":"call_1","name":"f",
           "arguments":"{}","status":"completed"}
        ],
        "usage":{"input_tokens":1,"output_tokens":1,"total_tokens":2}
      }))

      payload.output[0].kind.compaction?.should be_true
      payload.output[0].compaction.not_nil!["encrypted_content"].as_s.should eq("...")
      payload.output[1].kind.message?.should be_true
      payload.output[2].kind.function_call?.should be_true
    end
  end
end
