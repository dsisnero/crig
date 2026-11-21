require "../../../../spec_helper"

# The frame classification a Gemini generate-content decoder needs (upstream
# `providers/gemini/streaming.rs::GenerateContentDecoder::classify`, #2538).
#
# From upstream's classifier (and the deepwiki account of it, 2026-11-20): a JSON
# frame is **a chunk** when it carries any of `candidates`, `usageMetadata`,
# `promptFeedback` or `error`; a frame carrying only `responseId` is **metadata**
# about the reply, not a chunk; any other valid JSON is **unmodeled**. This is the
# first reusable half of the decoder — the part both the unary reply and the SSE
# stream share — so it lands ahead of the decoder class itself.
private alias Frame = Crig::Providers::Gemini::Wire::GenerateContentFrame

describe Frame do
  it "reads a chunk from any of the four markers" do
    [
      %({"candidates":[{"content":{"parts":[{"text":"hi"}]}}]}),
      %({"usageMetadata":{"promptTokenCount":3}}),
      %({"promptFeedback":{"blockReason":"SAFETY"}}),
      %({"error":{"code":400,"message":"bad"}}),
    ].each do |body|
      Frame.classify(body).should eq(Frame::Kind::Chunk), body
    end
  end

  it "reads a response id on its own as metadata, not a chunk" do
    Frame.classify(%({"responseId":"resp-1"})).should eq(Frame::Kind::Metadata)
    Frame.classify(%({"responseId":"resp-1","modelVersion":"gemini-2.5-flash"}))
      .should eq(Frame::Kind::Metadata)
  end

  it "reads other valid JSON as unmodeled, and broken JSON as corrupt" do
    Frame.classify(%({"somethingElse":1})).should eq(Frame::Kind::Unknown)
    Frame.classify("not json").should eq(Frame::Kind::Corrupt)
  end

  it "merges a part into the open block, or starts one" do
    # Consecutive text (or thought) parts append; a signature on the open run
    # ends it; empty unsigned text says nothing; another kind starts a block.
    Frame.merge(:text, false, :text, false, false).should eq(Frame::Merge::Append)
    Frame.merge(:reasoning, false, :reasoning, false, false).should eq(Frame::Merge::Append)
    Frame.merge(:text, true, :text, false, true).should eq(Frame::Merge::New)
    Frame.merge(nil, false, :text, false, false).should eq(Frame::Merge::New)
    Frame.merge(:text, false, :reasoning, false, false).should eq(Frame::Merge::New)
    Frame.merge(:text, false, :text, true, false).should eq(Frame::Merge::Ignore)
    Frame.merge(:text, false, :text, true, true).should eq(Frame::Merge::Append)
  end

  it "holds a finish reason a later chunk may supersede" do
    # Upstream's decoder does not end on STOP or a token ceiling: a hosted-tool
    # round can send an intermediate finish first (deepwiki, 2026-11-20).
    [Crig::Providers::Gemini::FinishReason::Stop,
     Crig::Providers::Gemini::FinishReason::MaxTokens,
     Crig::Providers::Gemini::FinishReason::FinishReasonUnspecified].each do |reason|
      Frame.held?(reason).should be_true
    end

    [Crig::Providers::Gemini::FinishReason::Safety,
     Crig::Providers::Gemini::FinishReason::MalformedFunctionCall,
     Crig::Providers::Gemini::FinishReason::Recitation].each do |reason|
      Frame.held?(reason).should be_false
    end
  end

  it "reads an empty object as unmodeled, never a chunk" do
    Frame.classify("{}").should eq(Frame::Kind::Unknown)
  end
end
