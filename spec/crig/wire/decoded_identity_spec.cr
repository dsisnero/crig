require "../../spec_helper"
require "../../support/gemini_generate_content"

# The wire boundary between a transport and a decoder (upstream #2538's
# `Decoded`/`Reply`): what a reply carries must not depend on *how* the
# transport delivered it, and the facts the driver writes (provider, request id,
# the provider document) are stamped once — a decoder's own record fills `raw`
# only when the transport stated no whole body, and neither overwrites the
# other downstream.
private alias GenerateContent = Crig::Providers::Gemini::Wire::GenerateContent

# The same turn as one buffered body and as two streamed chunks.
private def buffered_reply : String
  %({"candidates":[{"content":{"parts":[{"text":"cedar"}],"role":"model"},"finishReason":"STOP","index":0}],"modelVersion":"gemini-2.5-flash","responseId":"resp-1","usageMetadata":{"candidatesTokenCount":2,"promptTokenCount":22,"totalTokenCount":24}})
end

private def streamed_reply : Array(String)
  [
    %({"candidates":[{"content":{"parts":[{"text":"cedar"}],"role":"model"},"index":0}],"modelVersion":"gemini-2.5-flash","responseId":"resp-1"}),
    %({"candidates":[{"content":{"parts":[],"role":"model"},"finishReason":"STOP","index":0}],"usageMetadata":{"candidatesTokenCount":2,"promptTokenCount":22,"totalTokenCount":24},"responseId":"resp-1"}),
  ]
end

describe "a decoded reply at the transport boundary" do
  it "normalizes the same turn identically however the transport delivered it" do
    buffered = gemini_unary(buffered_reply)
    streamed = gemini_stream(streamed_reply)

    gemini_texts(buffered).should eq(["cedar"])
    gemini_texts(streamed).should eq(["cedar"])
    streamed.usage.total_tokens.should eq(buffered.usage.total_tokens)
    streamed.finish_reason.not_nil!.kind.stop?.should be_true
    buffered.finish_reason.not_nil!.kind.stop?.should be_true
    streamed.provider.should eq(buffered.provider)
    buffered.provider.should eq("gcp.gemini")
  end

  it "keeps the transport's whole body as the reply's document" do
    # The wire's reassembler rebuilds the same body from chunks; a whole body
    # outranks it, so what the provider sent is never replaced.
    body = buffered_reply
    response = Crig::Driver::Model.new(
      Crig::Providers::Gemini::GeminiConfig.new("test-key").completion("gemini-2.5-flash"),
      WireSpecLocalTransport.new(
        [Crig::HttpClient::WireFrame.text(body)],
        document: JSON.parse(body),
      ),
    ).call(gemini_wire_request)

    response.raw_response.should eq(JSON.parse(body))
    response.response_id.should eq("resp-1")
    response.model.should eq("gemini-2.5-flash")
  end

  it "rebuilds the body a stream states when it carries no whole body" do
    response = gemini_stream(streamed_reply)

    # A stream has no single body, so `raw` is the `generateContent` body the
    # wire's reassembler folds out of the chunks: the same shape a unary
    # reply's bytes are, its finish reason inside its candidate.
    response.raw_response["responseId"].as_s.should eq("resp-1")
    response.raw_response["modelVersion"].as_s.should eq("gemini-2.5-flash")
    response.raw_response["candidates"][0]["finishReason"].as_s.should eq("STOP")
    response.raw_response["usageMetadata"]["totalTokenCount"].as_i.should eq(24)
  end

  it "stamps the driver's request id beside the provider's own" do
    transport = WireSpecLocalTransport.new(
      [Crig::HttpClient::WireFrame.text(buffered_reply)],
      request_id: "req-1",
      document: JSON.parse(buffered_reply),
    )
    response = Crig::Driver::Model.new(
      Crig::Providers::Gemini::GeminiConfig.new("test-key").completion("gemini-2.5-flash"),
      transport,
    ).call(gemini_wire_request)

    # The transport's id is the driver's; the reply's own id is the provider's,
    # and the two are kept apart.
    response.provider_request_id.should eq("req-1")
    response.response_id.should eq("resp-1")
  end
end
