require "../../../../spec_helper"

# The two facts a GenerateContent frame states about itself (upstream
# `providers/gemini/streaming.rs`, #2538): which markers make it a chunk, and
# which make it metadata and nothing more. `GenerateContentDecoder#classify`
# hands both to the shared marker classifier, so these cells state the input
# that classifier reads — `generate_content_decoder_spec.cr` states the events
# it produces.
private alias Frame = Crig::Providers::Gemini::Wire::GenerateContentFrame

describe Frame do
  it "names the four chunk markers upstream recognizes" do
    Frame::CHUNK_MARKERS.should eq(%w[candidates usageMetadata promptFeedback error])
  end

  it "reads a response id on its own as analysis-only metadata" do
    Frame.analysis_only?(%({"responseId":"resp-1"})).should be_true
  end

  it "does not read a frame carrying anything else as metadata" do
    # A chunk, or a frame with an unmodeled field beside the id, is not
    # metadata: only the id alone restates the reply.
    Frame.analysis_only?(%({"responseId":"resp-1","modelVersion":"gemini-2.5-flash"}))
      .should be_false
    Frame.analysis_only?(%({"candidates":[],"responseId":"resp-1"})).should be_false
    Frame.analysis_only?(%({"somethingElse":1})).should be_false
  end

  it "does not read broken JSON as metadata" do
    Frame.analysis_only?("not json").should be_false
  end
end
