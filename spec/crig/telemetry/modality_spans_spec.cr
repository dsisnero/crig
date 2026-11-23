require "../../spec_helper"

# The media modalities' spans (upstream #2390, `operation/modality.rs`'s
# `modality_operation!` declarations): each of the three operations folds
# through `Operation::Traced` under its canonical GenAI span, so a transcript,
# an image and an audio clip are instrumented exactly as a completion, an
# embedding or a rerank is, and the driver's facts are stamped on the response.
#
# One cell per operation, against the OpenAI family's wires, because the
# operation (not the provider) is what owns the span.
private def modality_config : Crig::Providers::OpenAI::OpenAIConfig
  Crig::Providers::OpenAI::OpenAIConfig
    .with_key(Crig::Providers::OpenAI::Wire::Dialects::OPENAI, "test-key")
end

private def modality_transcript : Crig::TranscriptionResponse
  reply = %({"text":"hello world","usage":{"type":"tokens","input_tokens":5,"output_tokens":2,"total_tokens":7}})
  Crig::Driver::Model.new(
    modality_config.transcription("gpt-4o-transcribe"),
    WireSpecLocalTransport.new(
      [Crig::HttpClient::WireFrame.text(reply)],
      request_id: "req-1",
      document: JSON.parse(reply),
    ),
  ).call(Crig::TranscriptionRequest.new(Bytes[0x52_u8, 0x49_u8, 0x46_u8, 0x46_u8], "clip.wav"))
end

private def modality_image : Crig::ImageGenerationResponse
  reply = %({"created":1,"data":[{"b64_json":"aW1n"}]})
  Crig::Driver::Model.new(
    modality_config.image_generation("gpt-image-1"),
    WireSpecLocalTransport.new(
      [Crig::HttpClient::WireFrame.text(reply)],
      request_id: "req-2",
      document: JSON.parse(reply),
    ),
  ).call(Crig::ImageGenerationRequest.new("a cat", 1024, 1024))
end

private def modality_audio : Crig::AudioGenerationResponse
  audio = Bytes[0x49_u8, 0x44_u8, 0x33_u8]
  Crig::Driver::Model.new(
    modality_config.audio_generation("gpt-4o-mini-tts"),
    WireSpecLocalTransport.new(
      [Crig::HttpClient::WireFrame.bytes(audio)],
      request_id: "req-3",
    ),
  ).call(Crig::AudioGenerationRequest.new("hello", "nova", 1.0_f32))
end

describe "the media modalities' spans (upstream telemetry)" do
  it "records a transcription on its canonical span and stamps the response" do
    subscriber = with_span_capture do |_capture|
      response = modality_transcript
      response.text.should eq("hello world")
      # The driver's facts are stamped on the response, not left on the wire.
      response.provider.should eq("openai")
      response.provider_request_id.should eq("req-1")
    end

    opened = subscriber.spans.map { |(attributes, _id)| SpanCaptureSubscriber.initial_values(attributes) }
    opened.each do |initial|
      initial["gen_ai.operation.name"].should eq("transcription")
      initial["gen_ai.provider.name"].should eq("openai")
    end
    subscriber.records.should contain({"transcription", "gen_ai.usage.input_tokens", "5"})
  end

  it "records an image generation on its canonical span and stamps the response" do
    subscriber = with_span_capture do |_capture|
      response = modality_image
      response.image.should_not be_empty
      response.provider.should eq("openai")
      response.provider_request_id.should eq("req-2")
    end

    opened = subscriber.spans.map { |(attributes, _id)| SpanCaptureSubscriber.initial_values(attributes) }
    opened.each do |initial|
      initial["gen_ai.operation.name"].should eq("image_generation")
      initial["gen_ai.provider.name"].should eq("openai")
    end
  end

  it "records an audio generation on its canonical span and stamps the response" do
    subscriber = with_span_capture do |_capture|
      response = modality_audio
      response.audio.should_not be_empty
      response.provider.should eq("openai")
      response.provider_request_id.should eq("req-3")
    end

    opened = subscriber.spans.map { |(attributes, _id)| SpanCaptureSubscriber.initial_values(attributes) }
    opened.each do |initial|
      initial["gen_ai.operation.name"].should eq("audio_generation")
      initial["gen_ai.provider.name"].should eq("openai")
    end
  end
end
