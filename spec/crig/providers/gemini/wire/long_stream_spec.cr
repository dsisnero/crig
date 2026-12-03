require "../../../../support/gemini_native"
require "../../../../support/span_capture"

describe "GenerateContent original long-stream metadata" do
  it "a_long_stream_records_its_response_metadata_once" do
    chunk = JSON.parse(%({"candidates":[{"content":{"parts":[{"text":"word "}],"role":"model"},"index":0}],"modelVersion":"gemini-3-flash-preview","responseId":"id_REDACTED_1","usageMetadata":{"candidatesTokenCount":3,"promptTokenCount":14,"totalTokenCount":17}}))
    last = JSON.parse(%({"candidates":[{"content":{"parts":[{"text":"end"}],"role":"model"},"finishReason":"STOP","index":0}],"modelVersion":"gemini-3-flash-preview","responseId":"id_REDACTED_1","usageMetadata":{"candidatesTokenCount":65,"promptTokenCount":14,"totalTokenCount":79}}))
    frames = Array.new(64) { Crig::HttpClient::WireFrame.text(chunk.to_json) } + [Crig::HttpClient::WireFrame.text(last.to_json)]
    response = nil
    capture = with_span_capture do
      driver = Crig::Driver::Model.new(GeminiNative.wire, WireSpecStreamTransport.new(frames))
      response = driver.stream(GeminiNative.request).finish
    end
    reply = response.not_nil!
    reply.usage.output_tokens.should eq(65)
    reply.origin.response_id.should eq("id_REDACTED_1")
    reply.model.should eq("gemini-3-flash-preview")
    reply.choice.compact_map(&.text.try(&.text)).join.should eq("word " * 64 + "end")
    capture.spans.select { |(attributes, _)| attributes.metadata.name == "generate_content" }.size.should eq(1)
    # The capture separates span creation from explicit field recordings.
    capture.records.select { |(_, field, _)| field == "gen_ai.response.id" }.should eq([{"generate_content", "gen_ai.response.id", "id_REDACTED_1"}])
    capture.records.select { |(_, field, _)| field == "gen_ai.response.model" }.should eq([{"generate_content", "gen_ai.response.model", "gemini-3-flash-preview"}])
  end
end
