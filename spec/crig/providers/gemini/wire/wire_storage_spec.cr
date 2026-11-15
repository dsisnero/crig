require "../../../../spec_helper"

# Gemini's wires as storable values (upstream derives `Serialize`/`Deserialize`
# on every wire, #2538): each holds its configuration rather than a live client,
# so a host stores one in configuration and reloads it — without the credential,
# which the stored configuration keeps as a sentinel until one is supplied
# again.
private alias StoredGeminiConfig = Crig::Providers::Gemini::GeminiConfig
private alias StoredGeminiVerify = Crig::Providers::Gemini::Wire::VerifyKey
private alias StoredGeminiTranscriptions = Crig::Providers::Gemini::Wire::Transcriptions
private alias StoredGeminiImages = Crig::Providers::Gemini::Wire::Images
private alias StoredGeminiCachedContents = Crig::Providers::Gemini::Wire::CachedContents

private def stored_gemini_config : StoredGeminiConfig
  StoredGeminiConfig.new("gemini-stored-key", "http://127.0.0.1:1")
end

private def stored_gemini_transcription_request : Crig::TranscriptionRequest
  Crig::TranscriptionRequest.new("audio bytes".to_slice, "audio.mp3")
end

private def stored_gemini_image_request : Crig::ImageGenerationRequest
  Crig::ImageGenerationRequest.new("a red square", 512, 512)
end

describe "a stored Gemini wire" do
  it "writes each wire the way upstream derives it" do
    config = stored_gemini_config

    verify = JSON.parse(StoredGeminiVerify.new(config).to_json)
    verify.as_h.keys.should eq(["provider"])
    verify["provider"]["api_key"].as_s.should eq("[redacted]")

    transcriptions = JSON.parse(
      StoredGeminiTranscriptions.new(config, "gemini-2.5-flash").to_json,
    )
    transcriptions.as_h.keys.should eq(%w[provider model])
    transcriptions["model"].as_s.should eq("gemini-2.5-flash")

    images = JSON.parse(StoredGeminiImages.new(config, "gemini-2.5-flash-image").to_json)
    images.as_h.keys.should eq(%w[provider model])
    images["model"].as_s.should eq("gemini-2.5-flash-image")

    caches = JSON.parse(StoredGeminiCachedContents.new(config, 25).to_json)
    caches.as_h.keys.should eq(%w[provider page_size])
    caches["page_size"].as_i.should eq(25)

    # No key material anywhere.
    [
      StoredGeminiVerify.new(config),
      StoredGeminiTranscriptions.new(config, "gemini-2.5-flash"),
      StoredGeminiImages.new(config, "gemini-2.5-flash-image"),
      StoredGeminiCachedContents.new(config, 25),
    ].each do |wire|
      wire.to_json.should_not contain("gemini-stored-key")
    end
  end

  it "reloads without the credential, and takes one again" do
    stored = StoredGeminiTranscriptions.new(stored_gemini_config, "gemini-2.5-flash").to_json

    reloaded = StoredGeminiTranscriptions.from_json(stored)
    reloaded.model.should eq("gemini-2.5-flash")
    reloaded.provider.api_key.expose.should be_empty

    restored = StoredGeminiTranscriptions.new(
      reloaded.provider.with_api_key("gemini-live-key"),
      reloaded.model,
    )
    encoded = restored.encode(stored_gemini_transcription_request, Crig::Wire::Mode::Unary)
    encoded.request.resource.should contain("key=gemini-live-key")
    encoded.request.resource.should_not contain("redacted")
  end

  it "encodes the same request after a store and reload" do
    config = stored_gemini_config

    live_transcription = StoredGeminiTranscriptions.new(config, "gemini-2.5-flash")
    reloaded_transcription = StoredGeminiTranscriptions.from_json(live_transcription.to_json)
    live_encoded = live_transcription.encode(
      stored_gemini_transcription_request,
      Crig::Wire::Mode::Unary,
    )
    # A reloaded wire carries no credential, so the host supplies it again
    # before the two requests can be compared.
    reloaded_transcription.provider.api_key.expose.should be_empty
    reloaded_transcription = StoredGeminiTranscriptions.new(
      reloaded_transcription.provider.with_api_key("gemini-stored-key"),
      reloaded_transcription.model,
    )
    reloaded_encoded = reloaded_transcription.encode(
      stored_gemini_transcription_request,
      Crig::Wire::Mode::Unary,
    )
    reloaded_encoded.request.resource.should eq(live_encoded.request.resource)
    JSON.parse(String.new(reloaded_encoded.body.bytes.not_nil!)).should eq(
      JSON.parse(String.new(live_encoded.body.bytes.not_nil!)),
    )

    live_images = StoredGeminiImages.new(config, "gemini-2.5-flash-image")
    reloaded_images = StoredGeminiImages.from_json(live_images.to_json)
    live_image_body = live_images.encode(stored_gemini_image_request, Crig::Wire::Mode::Unary)
    reloaded_images = StoredGeminiImages.new(
      reloaded_images.provider.with_api_key("gemini-stored-key"),
      reloaded_images.model,
    )
    reloaded_image_body = reloaded_images.encode(
      stored_gemini_image_request,
      Crig::Wire::Mode::Unary,
    )
    reloaded_image_body.request.resource.should eq(live_image_body.request.resource)
    JSON.parse(String.new(reloaded_image_body.body.bytes.not_nil!)).should eq(
      JSON.parse(String.new(live_image_body.body.bytes.not_nil!)),
    )
  end

  it "verifies and lists from a reloaded wire" do
    config = stored_gemini_config

    verify = StoredGeminiVerify.from_json(StoredGeminiVerify.new(config).to_json)
    encoded = verify.encode(nil, Crig::Wire::Mode::Unary)
    encoded.request.method.should eq("GET")
    encoded.request.path.should eq("/v1beta/models")

    caches = StoredGeminiCachedContents.from_json(
      StoredGeminiCachedContents.new(config, 25).to_json,
    )
    caches.page_size.should eq(25)
    listed = caches.encode(
      Crig::Providers::Gemini::CachedContentRequest.list,
      Crig::Wire::Mode::Unary,
    )
    listed.request.resource.should contain("pageSize=25")
  end
end
