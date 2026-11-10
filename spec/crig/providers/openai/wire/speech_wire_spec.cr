require "../../../../spec_helper"

# The OpenAI family's speech wire (upstream
# `providers/openai/wire/modality.rs`'s `Speech`/`SpeechDecoder`): the dialect
# names the body, and the body names the reply shape — the audio bytes
# themselves for OpenAI and xAI, a base64 JSON envelope for Hyperbolic.
private def speech_request(
  text : String = "hello",
  voice : String = "nova",
  speed : Float32 = 1.0_f32,
  additional_params : JSON::Any? = nil,
) : Crig::AudioGenerationRequest
  Crig::AudioGenerationRequest.new(text, voice, speed, additional_params)
end

private def speech_body(
  config : Crig::Providers::OpenAI::OpenAIConfig,
  model : String,
  request : Crig::AudioGenerationRequest,
) : JSON::Any
  encoded = config.audio_generation(model).encode(request, Crig::Wire::Mode::Unary)
  JSON.parse(String.new(encoded.body.bytes || Bytes.empty))
end

private def speech_response(
  config : Crig::Providers::OpenAI::OpenAIConfig,
  model : String,
  frames : Array(Crig::HttpClient::WireFrame),
  document : JSON::Any? = nil,
) : Crig::AudioGenerationResponse
  Crig::Driver::Model.new(
    config.audio_generation(model),
    WireSpecLocalTransport.new(frames, request_id: "req-1", document: document),
  ).call(speech_request)
end

describe "OpenAI speech wire (v0.43)" do
  # Ported from `providers/openai/wire/modality/tests.rs`'s
  # `the_xai_speech_body_differs_from_openais`: xAI spells the endpoint
  # `/v1/tts` and takes a body of its own, defaulting the voice to `eve`.
  it "sends xAI's body and defaults its voice, unlike OpenAI's" do
    xai = Crig::Providers::OpenAI::OpenAIConfig
      .with_key(Crig::Providers::OpenAI::Wire::Dialects::XAI, "k")

    encoded = xai.audio_generation("tts-1").encode(speech_request, Crig::Wire::Mode::Unary)
    # Crystal's request carries the request target; the host lives with the
    # transport (documented divergence from upstream's full-URI assertion).
    encoded.request.resource.should eq("/v1/tts")
    body = speech_body(xai, "tts-1", speech_request)
    body["voice_id"].as_s.should eq("nova")
    body["text"].as_s.should eq("hello")
    body["language"].as_s.should eq("en")
    body["model"]?.should be_nil

    # The voice its client defaulted to when the caller named none.
    defaulted = speech_body(xai, "tts-1", speech_request(voice: ""))
    defaulted["voice_id"].as_s.should eq("eve")

    # OpenAI's own body is the other shape, at the other path.
    openai = Crig::Providers::OpenAI::OpenAIConfig.new("sk")
    openai_encoded = openai.audio_generation("tts-1").encode(speech_request, Crig::Wire::Mode::Unary)
    openai_encoded.request.resource.should eq("/v1/audio/speech")
    openai_body = speech_body(openai, "tts-1", speech_request)
    openai_body["voice"].as_s.should eq("nova")
    openai_body["input"].as_s.should eq("hello")
    openai_body["model"].as_s.should eq("tts-1")
  end

  # Ported from `providers/openai/wire/modality/tests.rs`'s
  # `azure_speech_carries_its_own_api_version`: the speech endpoint is
  # versioned separately from every other Azure route.
  it "carries Azure's speech version on the speech route only" do
    azure = Crig::Providers::OpenAI::OpenAIConfig
      .with_key(Crig::Providers::OpenAI::Wire::Dialects::AZURE, "k")
      .with_base_url("https://example.openai.azure.com")
      .with_api_version("2024-10-21")
      .with_audio_api_version("2025-04-01-preview")

    encoded = azure.audio_generation("my-tts").encode(speech_request(voice: "alloy"), Crig::Wire::Mode::Unary)
    encoded.request.resource.should eq(
      "/openai/deployments/my-tts/audio/speech?api-version=2025-04-01-preview"
    )

    # Every other Azure route keeps the general version.
    azure.embedding("my-embed").encode(["a"], Crig::Wire::Mode::Unary)
      .request.resource.should end_with("?api-version=2024-10-21")
  end

  # Ported from `providers/openai/wire/modality/tests.rs`'s
  # `the_hyperbolic_speech_body_and_reply_differ_from_openais`: Hyperbolic
  # addresses speech by language and answers with base64 in a JSON envelope.
  it "sends Hyperbolic's language body and decodes its base64 envelope" do
    hyperbolic = Crig::Providers::OpenAI::OpenAIConfig
      .with_key(Crig::Providers::OpenAI::Wire::Dialects::HYPERBOLIC, "hb")
    request = speech_request(voice: "EN-US")

    encoded = hyperbolic.audio_generation("EN").encode(request, Crig::Wire::Mode::Unary)
    encoded.request.resource.should eq("/v1/audio/generation")
    body = speech_body(hyperbolic, "EN", request)
    # The "model" handle IS the language tag.
    body["language"].as_s.should eq("EN")
    body["speaker"].as_s.should eq("EN-US")
    body["text"].as_s.should eq("hello")
    body["speed"].as_f.should eq(1.0)
    body["model"]?.should be_nil
    body["voice"]?.should be_nil

    reply = %({"audio":"aGk="})
    response = speech_response(
      hyperbolic,
      "EN",
      [Crig::HttpClient::WireFrame.text(reply)],
      document: JSON.parse(reply),
    )
    response.audio.should eq(Slice[0x68_u8, 0x69_u8])
    response.provider.should eq("hyperbolic")
    response.raw.should eq(JSON.parse(reply))

    # OpenAI's own endpoint answers with the bytes themselves, so the same
    # decoder must not go looking for an envelope there.
    raw = Slice[0x49_u8, 0x44_u8, 0x33_u8, 0x04_u8]
    openai = speech_response(
      Crig::Providers::OpenAI::OpenAIConfig.new("sk"),
      "tts-1",
      [Crig::HttpClient::WireFrame.bytes(raw)],
    )
    openai.audio.should eq(raw)
    openai.provider.should eq("openai")
    # There is no reply document, so `raw` stays null rather than restating
    # the audio.
    openai.raw.raw.should be_nil
  end

  it "merges additional params last, so they can reach the endpoint's own fields" do
    body = speech_body(
      Crig::Providers::OpenAI::OpenAIConfig.new("sk"),
      "gpt-4o-mini-tts",
      speech_request(additional_params: JSON.parse(%({"response_format":"mp3","instructions":"calm"}))),
    )

    body["response_format"].as_s.should eq("mp3")
    body["instructions"].as_s.should eq("calm")
    body["model"].as_s.should eq("gpt-4o-mini-tts")
  end

  it "fails a Hyperbolic reply that is not a speech envelope" do
    hyperbolic = Crig::Providers::OpenAI::OpenAIConfig
      .with_key(Crig::Providers::OpenAI::Wire::Dialects::HYPERBOLIC, "hb")

    # An envelope of another shape, and a reply that is not an object at all.
    [%({"message":"nope"}), %(["nope"])].each do |reply|
      error = expect_raises(Crig::ProviderError) do
        speech_response(hyperbolic, "EN", [Crig::HttpClient::WireFrame.text(reply)])
      end
      error.kind.should eq(Crig::ErrorKind::Response)
    end
  end

  it "fails a Hyperbolic envelope whose audio is not base64" do
    error = expect_raises(Crig::ProviderError) do
      speech_response(
        Crig::Providers::OpenAI::OpenAIConfig
          .with_key(Crig::Providers::OpenAI::Wire::Dialects::HYPERBOLIC, "hb"),
        "EN",
        [Crig::HttpClient::WireFrame.text(%({"audio":"not base64!"}))],
      )
    end
    error.kind.should eq(Crig::ErrorKind::Response)
  end

  # Upstream uses base64's BASE64_STANDARD engine: canonical padding and
  # trailing bits are required, and URL-safe symbols/whitespace are refused.
  ["_w==", "aGk", "aGk===", "aGk=\n", "aGl="].each do |audio|
    it "rejects noncanonical Hyperbolic base64 #{audio.inspect}" do
      error = expect_raises(Crig::ProviderError) do
        speech_response(
          Crig::Providers::OpenAI::OpenAIConfig
            .with_key(Crig::Providers::OpenAI::Wire::Dialects::HYPERBOLIC, "hb"),
          "EN",
          [Crig::HttpClient::WireFrame.text({"audio" => audio}.to_json)],
        )
      end
      error.kind.should eq(Crig::ErrorKind::Response)
    end
  end

  it "accepts canonical Hyperbolic base64 including empty and binary audio" do
    {"" => Bytes.empty, "/w==" => Bytes[255_u8]}.each do |audio, expected|
      response = speech_response(
        Crig::Providers::OpenAI::OpenAIConfig
          .with_key(Crig::Providers::OpenAI::Wire::Dialects::HYPERBOLIC, "hb"),
        "EN",
        [Crig::HttpClient::WireFrame.text({"audio" => audio}.to_json)],
      )
      response.audio.should eq(expected)
    end
  end
end
