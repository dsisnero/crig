require "../../../../spec_helper"

# Ported from `providers/openai/responses_api/streaming/tests.rs`'s
# `classify_responses_frame` cells (upstream #2258): a tag this client models
# decodes to its typed chunk, a tag it does not model stays unknown so the
# stream can keep going, invalid JSON is corrupt, and a known tag whose payload
# is defective is corrupt rather than silently dropped.
private def responses_classify(data : String) : Crig::Wire::WireEvent(Crig::Providers::OpenAI::ResponsesEvent)
  Crig::Providers::OpenAI::ResponsesDecoder.new.classify(Crig::HttpClient::WireFrame.text(data))
end

describe Crig::Providers::OpenAI::ResponsesDecoder do
  describe "frame classification (upstream #2258)" do
    it "decodes a known event into its typed chunk" do
      event = responses_classify(<<-JSON)
        {"type":"response.output_text.delta","item_id":"msg_1","output_index":0,
         "content_index":0,"sequence_number":1,"delta":"hi"}
        JSON

      event.kind.known?.should be_true
      chunk = event.known.not_nil!.chunk.not_nil!
      delta = chunk.as(Crig::Providers::OpenAI::StreamingDeltaChunk).chunk
      delta.data.as(Crig::Providers::OpenAI::OutputTextDelta).chunk.delta.should eq("hi")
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

    it "classifies a known event with a defective payload as corrupt" do
      event = responses_classify(<<-JSON)
        {"type":"response.output_text.delta","item_id":"msg_1","output_index":0,
         "content_index":0,"sequence_number":1,"delta":42}
        JSON

      event.kind.corrupt?.should be_true
    end
  end
end
