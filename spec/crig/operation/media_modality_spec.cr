require "../../spec_helper"

# The three media modality operations (upstream `operation/modality.rs`'s
# `Transcription`, `ImageGeneration` and `AudioGeneration`, #2390/#2538): each
# folds its reply through `Stamped` under its canonical span, writes the
# driver's facts over whatever the decoder recorded, and records the response's
# identity and usage on that span. Upstream ships no per-modality cells — its
# `operation/modality/tests.rs` pins the same facts for rerank and embeddings —
# so these characterize the three each modality shares.
private def media_descriptor(model : String? = "wire-model") : Crig::Wire::Descriptor
  Crig::Wire::Descriptor.new("wire").model(model)
end

private def media_call(model : String? = "wire-model") : Crig::Wire::Call
  Crig::Wire::Call.new(media_descriptor(model), Crig::Wire::Mode::Unary)
end

private def media_reply(
  provider_request_id : String? = "req-1",
  raw : JSON::Any = JSON::Any.new(nil),
) : Crig::Wire::Reply
  Crig::Wire::Reply.new(provider: "wire", raw: raw, provider_request_id: provider_request_id)
end

private def media_request : Crig::TranscriptionRequest
  Crig::TranscriptionRequest.new(Bytes[1_u8, 2_u8, 3_u8], "clip.wav")
end

describe "Operation::Transcription" do
  it "stamps the driver's facts and records the transcript on its span" do
    decoded = Crig::TranscriptionResponse.new(
      "hello world",
      usage: Crig::Completion::Usage.new(input_tokens: 5, output_tokens: 2),
      provider: "decoder",
      model: "",
      response_id: "",
      provider_request_id: "decoder-req",
    )

    response = nil
    subscriber = with_span_capture do |_capture|
      fold = Crig::Operation::Transcription.new.fold(media_request, media_call)
      response = fold.finish(decoded, media_reply)
    end

    # The driver wrote its own facts over the decoder's, dropping the empty
    # model and id the decoder reported.
    response.not_nil!.provider.should eq("wire")
    response.not_nil!.provider_request_id.should eq("req-1")
    response.not_nil!.model.should be_nil
    response.not_nil!.response_id.should be_nil
    response.not_nil!.raw.raw.should be_nil

    # The transcript itself is untouched by the fold.
    response.not_nil!.text.should eq("hello world")
    subscriber.records.should contain({"transcription", "gen_ai.usage.input_tokens", "5"})
    subscriber.records.should contain({"transcription", "gen_ai.usage.output_tokens", "2"})
  end

  it "records the model and id the provider reported" do
    decoded = Crig::TranscriptionResponse.new(
      "hello world",
      model: "whisper-1",
      response_id: "resp-9",
    )

    subscriber = with_span_capture do |_capture|
      Crig::Operation::Transcription.new
        .fold(media_request, media_call)
        .finish(decoded, media_reply)
    end

    subscriber.records.should contain({"transcription", "gen_ai.response.model", "whisper-1"})
    subscriber.records.should contain({"transcription", "gen_ai.response.id", "resp-9"})
  end

  it "treats an empty request id the reply carries as no id" do
    response = Crig::Operation::Transcription.new
      .fold(media_request, media_call)
      .finish(Crig::TranscriptionResponse.new("hello"), media_reply(provider_request_id: ""))

    response.provider_request_id.should be_nil
  end
end

describe "Operation::ImageGeneration" do
  it "stamps the driver's facts and records the image on its span" do
    decoded = Crig::ImageGenerationResponse.new(
      Bytes[9_u8, 8_u8],
      usage: Crig::Completion::Usage.new(input_tokens: 3),
      provider: "decoder",
      raw: JSON.parse(%({"data":[{"b64_json":"…"}]})),
    )
    request = Crig::ImageGenerationRequest.new("draw a cat", 256, 256)

    response = nil
    subscriber = with_span_capture do |_capture|
      fold = Crig::Operation::ImageGeneration.new.fold(request, media_call)
      response = fold.finish(decoded, media_reply(raw: JSON.parse(%({"id": "body"}))))
    end

    response.not_nil!.image.should eq(Bytes[9_u8, 8_u8])
    response.not_nil!.provider.should eq("wire")
    response.not_nil!.provider_request_id.should eq("req-1")
    # The driver's reply document replaces the decoder's.
    response.not_nil!.raw["id"].as_s.should eq("body")
    subscriber.records.should contain({"image_generation", "gen_ai.usage.input_tokens", "3"})
  end
end

describe "Operation::AudioGeneration" do
  it "stamps the driver's facts and records the audio on its span" do
    decoded = Crig::AudioGenerationResponse.new(
      Bytes[4_u8, 5_u8],
      usage: Crig::Completion::Usage.new(output_tokens: 7),
      provider: "decoder",
    )
    request = Crig::AudioGenerationRequest.new("hello", "alloy", 1.0_f32)

    response = nil
    subscriber = with_span_capture do |_capture|
      fold = Crig::Operation::AudioGeneration.new.fold(request, media_call)
      response = fold.finish(decoded, media_reply)
    end

    response.not_nil!.audio.should eq(Bytes[4_u8, 5_u8])
    response.not_nil!.provider.should eq("wire")
    response.not_nil!.raw.raw.should be_nil
    subscriber.records.should contain({"audio_generation", "gen_ai.usage.output_tokens", "7"})
  end
end
