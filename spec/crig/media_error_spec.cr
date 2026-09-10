require "../spec_helper"

describe "media capability HTTP errors" do
  it "keeps response headers for audio, image, and transcription errors" do
    headers = HTTP::Headers{"Retry-After" => "20", "x-request-id" => "req-media"}

    audio_error = Crig::AudioGenerationError.from_http_response(429, %({"error":"slow down"}), headers)
    image_error = Crig::ImageGenerationError.from_http_response(429, %({"error":"slow down"}), headers)
    transcription_error = Crig::TranscriptionError.from_http_response(429, %({"error":"slow down"}), headers)

    audio_error.provider_response_status.should eq(429)
    image_error.provider_response_status.should eq(429)
    transcription_error.provider_response_status.should eq(429)
    audio_error.provider_response_body.should eq(%({"error":"slow down"}))
    image_error.provider_response_body.should eq(%({"error":"slow down"}))
    transcription_error.provider_response_body.should eq(%({"error":"slow down"}))
    audio_error.provider_response_headers.not_nil!["Retry-After"].should eq("20")
    image_error.provider_response_headers.not_nil!["x-request-id"].should eq("req-media")
    transcription_error.provider_response_headers.not_nil!["Retry-After"].should eq("20")
  end
end
