require "../../../../spec_helper"
require "../../../../support/gemini_native_history"

private alias GNT = GeminiNativeHistory

describe "GenerateContent native terminal and field rules" do
  it "reads unknown usage fields leniently and derives normalized totals from components" do
    fields = GNT.chunk(JSON.parse(%([{"text":"ok"}])).as_a, "STOP").as_h
    fields["usageMetadata"] = JSON.parse(%({"promptTokenCount":3,"candidatesTokenCount":2,"totalTokenCount":99,"thoughtsTokenCount":4,"toolUsePromptTokenCount":5,"cachedContentTokenCount":1,"trafficType":"ON_DEMAND_PRIORITY","promptTokensDetails":[{"modality":"HOLOGRAM","tokenCount":3}]}))
    [false, true].each do |streamed|
      response = GNT.decode([JSON::Any.new(fields)], streamed)
      response.usage.input_tokens.should eq(8)
      response.usage.output_tokens.should eq(6)
      response.usage.total_tokens.should eq(14)
      response.usage.cached_input_tokens.should eq(1)
      response.raw["usageMetadata"]["totalTokenCount"].as_i.should eq(99)
    end
    fields["usageMetadata"] = JSON.parse(%({"promptTokenCount":"3","candidatesTokenCount":false,"thoughtsTokenCount":-1,"toolUsePromptTokenCount":0.5}))
    response = GNT.decode([JSON::Any.new(fields)])
    response.usage.input_tokens.should eq(0)
    response.usage.output_tokens.should eq(0)
    response.usage.reasoning_tokens.should be_nil
  end

  it "preserves usage-only chunks and latest nonempty response identity" do
    usage = JSON.parse(%({"responseId":"r","modelVersion":"reported","usageMetadata":{"promptTokenCount":10,"candidatesTokenCount":5,"totalTokenCount":15}}))
    response = GNT.decode([usage, GNT.chunk(JSON.parse(%([{"text":"ok"}])).as_a, "STOP"), JSON.parse(%({"responseId":""}))], true)
    response.response_id.should eq("r")
    response.model.should eq("reported")
    response.usage.total_tokens.should eq(15)
    response.origin.try(&.model).should eq("gemini-3-flash-preview")
  end

  it "ends immediately on a failing reason and holds stop and length until EOF" do
    frames = [GNT.chunk(JSON.parse(%([{"text":"first"}])).as_a, "STOP"), GNT.chunk(JSON.parse(%([{"text":" second"}])).as_a, "MAX_TOKENS")]
    response = GNT.decode(frames, true)
    response.choice.first.text.try(&.text).should eq("first second")
    response.finish_reason.try(&.kind.length?).should be_true
    stopped = GNT.decode([GNT.chunk(JSON.parse(%([{"text":"safe"}])).as_a, "SAFETY"), GNT.chunk(JSON.parse(%([{"text":"dead"}])).as_a, "STOP")], true)
    stopped.choice.first.text.try(&.text).should eq("safe")
    stopped.finish_reason.try(&.kind.content_filter?).should be_true
  end

  it "preserves unknown and numeric reasons as terminal facts under the shared policy" do
    frame = GNT.chunk(JSON.parse(%([{"text":"kept"}])).as_a)
    frame["candidates"][0].as_h["finishReason"] = JSON::Any.new(999_i64)
    response = GNT.decode([frame], accept_unknown: true)
    response.finish_reason.try(&.to_wire).should eq("FINISH_REASON_999")
    response.choice.first.text.try(&.text).should eq("kept")
    %w[FINISH_REASON_UNSPECIFIED IMAGE_SAFETY IMAGE_PROHIBITED_CONTENT MODEL_ARMOR].each do |reason|
      response = GNT.decode([GNT.chunk(JSON.parse(%([{"text":"kept"}])).as_a, reason)], accept_unknown: true)
      expected = reason == "FINISH_REASON_UNSPECIFIED" ? Crig::Completion::FinishReason::Kind::Other : Crig::Completion::FinishReason::Kind::ContentFilter
      response.finish_reason.try(&.kind).should eq(expected)
    end
  end

  it "rejects malformed candidate/content/parts shapes without losing earlier partial text" do
    [JSON.parse(%({"candidates":{}})), JSON.parse(%({"candidates":[null]})), JSON.parse(%({"candidates":[{"content":42}]})), JSON.parse(%({"candidates":[{"content":{"parts":"wrong"}}]}))].each do |bad|
      expect_raises(Crig::ProviderError, /Gemini sent/) do
        GNT.decode([GNT.chunk(JSON.parse(%([{"text":"partial"}])).as_a), bad], true)
      end
    end
    [JSON.parse(%({"candidates":null})), JSON.parse(%({"candidates":[]}))].each do |empty|
      response = GNT.decode([empty, GNT.chunk(JSON.parse(%([{"text":"ok"}])).as_a, "STOP")], true)
      response.choice.first.text.try(&.text).should eq("ok")
    end
    with_null_error = GNT.chunk(JSON.parse(%([{"text":"ok"}])).as_a, "STOP").as_h
    with_null_error["error"] = JSON::Any.new(nil)
    GNT.decode([JSON::Any.new(with_null_error)]).choice.first.text.try(&.text).should eq("ok")
  end

  it "requires a string response ID for an analysis-only frame" do
    decoder = GNT.wire.decoder
    ["null", "123", "{}"].each do |id|
      frame = Crig::HttpClient::WireFrame.text(%({"responseId":#{id}}))
      decoder.classify(frame).kind.unknown?.should be_true
      Crig::Providers::Gemini::Wire::GenerateContentFrame.analysis_only?(frame.as_str).should be_false
    end
    decoder.classify(Crig::HttpClient::WireFrame.text(%({"responseId":"a","responseId":"b"}))).kind.known?.should be_true
  end

  it "keeps candidate metadata on streamed raw replies" do
    extra = JSON.parse(%({"groundingMetadata":{"webSearchQueries":["q"]},"urlContextMetadata":{"urlMetadata":[{"retrievedUrl":"https://example.com"}]},"safetyRatings":[{"category":"FUTURE","probability":"NEW"}],"citationMetadata":{"citationSources":[{"uri":"https://example.com"}]}}))
    response = GNT.decode([GNT.chunk(JSON.parse(%([{"text":"r"}])).as_a), GNT.chunk(JSON.parse(%([{"text":"ig"}])).as_a, "STOP", extra)], true)
    extra.as_h.each { |key, value| response.raw["candidates"][0][key].should eq(value) }
    response.raw["candidates"][0]["content"]["parts"].should eq(JSON.parse(%([{"text":"rig"}])))
  end

  it "classifies numeric prompt blocks and extended refusal reasons without a typed enum" do
    %w[IMAGE_SAFETY MODEL_ARMOR JAILBREAK].each do |reason|
      error = expect_raises(Crig::ProviderError) { GNT.decode([JSON.parse({"promptFeedback" => {"blockReason" => reason}}.to_json)]) }
      error.provider_response.try(&.refusal?).should be_true
      error.retryable?.should be_false
    end
    error = expect_raises(Crig::ProviderError) { GNT.decode([JSON.parse(%({"promptFeedback":{"blockReason":123}}))]) }
    error.provider_response.try(&.code).should eq("BLOCK_REASON_123")
    error.retryable?.should be_true
  end
end

# Upstream `gemini/completion.rs::usage_of` reads `u64` counts and sums the
# components with saturating arithmetic. A count past the signed range is a
# number `JSON::Any` cannot hold, so the frame is fed as its raw bytes; the
# normalized usage keeps it exact and the total stops at the unsigned maximum.
describe "GenerateContent full-width usage" do
  it "keeps a full-width count exact and saturates its component sums" do
    maximal = UInt64::MAX
    body = %({"candidates":[{"content":{"role":"model","parts":[{"text":"ok"}]},"finishReason":"STOP"}],"usageMetadata":{"promptTokenCount":#{maximal},"toolUsePromptTokenCount":5,"candidatesTokenCount":7,"thoughtsTokenCount":2,"cachedContentTokenCount":#{maximal - 1}}})
    [false, true].each do |streamed|
      response = GNT.decode_raw([body], streamed)
      response.usage.input_tokens.should eq(maximal)
      response.usage.output_tokens.should eq(9)
      response.usage.total_tokens.should eq(maximal)
      response.usage.tool_use_prompt_tokens.should eq(5)
      response.usage.reasoning_tokens.should eq(2)
      response.usage.cached_input_tokens.should eq(maximal - 1)
      response.usage.input_tokens.should_not be_nil
    end
  end

  it "reads a counter only as an integer, never as a string or a fraction" do
    body = %({"candidates":[{"content":{"role":"model","parts":[{"text":"ok"}]},"finishReason":"STOP"}],"usageMetadata":{"promptTokenCount":"7","candidatesTokenCount":1.5,"thoughtsTokenCount":-1}})
    response = GNT.decode_raw([body])
    response.usage.input_tokens.should eq(0)
    response.usage.output_tokens.should eq(0)
    response.usage.reasoning_tokens.should be_nil
  end
end
