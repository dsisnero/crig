require "../../../../spec_helper"

# Gemini's transcription wire (upstream `providers/gemini/transcription.rs` and
# `transcription/tests.rs`): a `POST` of `generateContent` whose audio rides
# inline, base64-encoded, under a transcription system instruction. Both modes
# send JSON and read a whole reply; no request-id header comes back.
private def gemini_transcription_wire(model : String = "gemini-3-flash-preview")
  Crig::Providers::Gemini::Wire::Transcriptions.new(
    Crig::Providers::Gemini::GeminiConfig.new("test-key", "http://127.0.0.1:1"),
    model,
  )
end

private def gemini_transcription_request(
  filename : String = "audio.mp3",
  temperature : Float64? = nil,
  additional_params : JSON::Any? = nil,
) : Crig::TranscriptionRequest
  Crig::TranscriptionRequest.new(
    "audio bytes".to_slice,
    filename,
    temperature: temperature,
    additional_params: additional_params,
  )
end

private def gemini_transcription_body(request : Crig::TranscriptionRequest) : JSON::Any
  encoded = gemini_transcription_wire.encode(request, Crig::Wire::Mode::Unary)
  JSON.parse(String.new(encoded.body.not_nil!.bytes.not_nil!))
end

private def gemini_transcription_call(reply : String)
  model = Crig::Driver::Model.new(
    gemini_transcription_wire,
    WireSpecLocalTransport.new([Crig::HttpClient::WireFrame.text(reply)], document: Crig::JSONUtils.parse_full_width(reply)),
  )
  model.call(gemini_transcription_request)
end

describe Crig::Providers::Gemini::Wire::Transcriptions do
  it "encodes the recorded generate_content request" do
    # Ported from `transcription/tests.rs::the_wire_encodes_the_recorded_generate_content_request`,
    # pinned against the cassette `gemini/transcription/transcription_smoke.yaml`.
    encoded = gemini_transcription_wire.encode(
      gemini_transcription_request,
      Crig::Wire::Mode::Unary,
    )

    request = encoded.request
    request.method.should eq("POST")
    request.resource.should eq("/v1beta/models/gemini-3-flash-preview:generateContent?key=test-key")
    request.headers["Content-Type"].should eq("application/json")
    # Gemini reports no transport request-id header.
    encoded.request_id_header.should be_nil

    body = JSON.parse(String.new(encoded.body.not_nil!.bytes.not_nil!))
    body["contents"][0]["role"].as_s.should eq("user")
    part = body["contents"][0]["parts"][0]
    part["inlineData"]["data"].as_s.should eq(Base64.strict_encode("audio bytes"))
    part["inlineData"]["mimeType"].as_s.should eq("audio/mpeg")
    part["thought"].as_bool.should be_false
    body["systemInstruction"]["parts"][0]["text"].as_s.should eq(
      Crig::Providers::Gemini::Wire::Transcriptions::TRANSCRIPTION_PREAMBLE,
    )
    body["systemInstruction"]["role"].as_s.should eq("model")
    body["generationConfig"].should eq(JSON.parse("{}"))
  end

  it "infers the container from the filename, defaulting to audio/mpeg" do
    {
      "clip.wav"  => "audio/wav",
      "clip.m4a"  => "audio/mp4",
      "clip.flac" => "audio/flac",
      "clip.ogg"  => "audio/ogg",
      "clip.bin"  => "audio/mpeg",
    }.each do |filename, expected|
      body = gemini_transcription_body(gemini_transcription_request(filename: filename))
      body["contents"][0]["parts"][0]["inlineData"]["mimeType"].as_s.should eq(expected)
    end
  end

  it "lets the request temperature outrank the one in additional params" do
    body = gemini_transcription_body(
      gemini_transcription_request(
        temperature: 0.25,
        additional_params: JSON.parse(%({"temperature":0.9,"maxOutputTokens":32})),
      ),
    )
    body["generationConfig"]["temperature"].as_f.should eq(0.25)
    body["generationConfig"]["maxOutputTokens"].as_i.should eq(32)
  end

  it "decodes the first candidate's visible text with its usage" do
    reply = %({"candidates":[{"content":{"role":"model","parts":[{"text":"Rig speaks"},{"text":" clearly"}]}}],"modelVersion":"gemini-3-flash-preview","responseId":"resp-1","usageMetadata":{"promptTokenCount":4,"candidatesTokenCount":2,"totalTokenCount":6}})

    response = gemini_transcription_call(reply)

    response.text.should eq("Rig speaks clearly")
    # Both identities come from the reply document, as upstream's `normalize`
    # states them.
    response.model.should eq("gemini-3-flash-preview")
    response.response_id.should eq("resp-1")
    response.usage.input_tokens.should eq(4)
    response.usage.output_tokens.should eq(2)
    response.usage.total_tokens.should eq(6)
    response.provider.should eq("gcp.gemini")
    # The port stamps the reply document onto every wire response, and Gemini
    # reports no request-id header.
    response.raw.should eq(JSON.parse(reply))
    response.provider_request_id.should be_nil
  end

  it "rejects a reply whose candidate list is empty" do
    # The markers must be present for the reply to classify as a known
    # document; an all-unknown reply is the driver's "ended early" failure.
    reply = %({"candidates":[],"modelVersion":"gemini-3-flash-preview","responseId":"resp-1"})

    error = expect_raises(Crig::ProviderError) { gemini_transcription_call(reply) }
    error.message.to_s.should contain("No response candidates in response")
  end

  it "rejects a reply whose only parts are thoughts" do
    reply = %({"candidates":[{"content":{"role":"model","parts":[{"thought":true,"text":"hmm"}]}}],"responseId":"resp-2"})

    error = expect_raises(Crig::ProviderError) { gemini_transcription_call(reply) }
    error.message.to_s.should contain("Response content contains no text")
  end
end

# The media reply reads its counters from the frame's own tokens (the Phase 9
# numeric boundary), so a count past the signed range keeps its value.
describe "Gemini transcription replies at full width" do
  it "keeps a full-width usage count exact" do
    maximal = UInt64::MAX
    reply = %({"candidates":[{"content":{"role":"model","parts":[{"text":"spoken"}]}}],"modelVersion":"gemini-3-flash-preview","responseId":"resp-max","usageMetadata":{"promptTokenCount":3,"candidatesTokenCount":#{maximal - 1}}})

    response = gemini_transcription_call(reply)

    response.text.should eq("spoken")
    response.usage.input_tokens.should eq(3)
    response.usage.output_tokens.should eq(maximal - 1)
    response.usage.total_tokens.should eq(maximal)
  end
end
