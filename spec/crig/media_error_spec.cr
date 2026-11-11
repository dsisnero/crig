require "../spec_helper"

describe "media capability HTTP errors" do
  it "keeps response headers for audio errors" do
    headers = HTTP::Headers{"Retry-After" => "20", "x-request-id" => "req-media"}

    audio_error = Crig::AudioGenerationError.from_http_response(429, %({"error":"slow down"}), headers)

    audio_error.provider_response_status.should eq(429)
    audio_error.provider_response_body.should eq(%({"error":"slow down"}))
    audio_error.provider_response_headers.not_nil!["Retry-After"].should eq("20")
  end
end
