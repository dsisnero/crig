require "../../../../spec_helper"

# Pinned streaming.rs classifies known types as raw JSON and reads fields
# leniently; unknown types pass through, while invalid JSON remains corrupt.
private def responses_classify(data : String) : Crig::Wire::WireEvent(Crig::Providers::OpenAI::ResponsesEvent)
  Crig::Providers::OpenAI::ResponsesDecoder.new.classify(Crig::HttpClient::WireFrame.text(data))
end

describe Crig::Providers::OpenAI::ResponsesDecoder do
  describe "frame classification (upstream #2258)" do
    it "retains a known event as its raw JSON frame" do
      event = responses_classify(<<-JSON)
        {"type":"response.output_text.delta","item_id":"msg_1","output_index":0,
         "content_index":0,"sequence_number":1,"delta":"hi"}
        JSON

      event.kind.known?.should be_true
      frame = event.known.try(&.frame) || raise "missing raw frame"
      frame["type"].as_s.should eq("response.output_text.delta")
      frame["delta"].as_s.should eq("hi")
    end

    it "leaves an unmodeled event type unknown, with its tag" do
      event = responses_classify(<<-JSON)
        {"type":"response.web_search_call.searching","output_index":0,"sequence_number":1}
        JSON

      event.kind.unknown?.should be_true
      event.event_type.should eq("response.web_search_call.searching")
    end

    it "classifies invalid JSON as corrupt" do
      responses_classify("{not json").kind.corrupt?.should be_true
    end

    it "classifies known types leniently while preserving retyped fields" do
      event = responses_classify(<<-JSON)
        {"type":"response.output_text.delta","item_id":"msg_1","output_index":0,
         "content_index":0,"sequence_number":1,"delta":42}
        JSON

      event.kind.known?.should be_true
      event.known.try(&.frame).try(&.["delta"].as_i).should eq(42)
    end
  end
end
