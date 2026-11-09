require "../../../../spec_helper"

# The OpenAI family's transcription wire (upstream
# `providers/openai/wire/modality.rs`'s `Transcriptions`): an OpenAI upload is
# multipart with the model in the form, an Azure deployment lives in the URL
# and leaves the form's model out, and OpenRouter's route takes a JSON body
# carrying the audio as base64 `input_audio`.
private def transcription_request(
  data : Bytes = Bytes[0x52_u8, 0x49_u8, 0x46_u8, 0x46_u8],
  filename : String = "clip.wav",
  language : String? = nil,
  prompt : String? = nil,
  temperature : Float64? = nil,
  additional_params : JSON::Any? = nil,
) : Crig::TranscriptionRequest
  Crig::TranscriptionRequest.new(
    data,
    filename,
    language: language,
    prompt: prompt,
    temperature: temperature,
    additional_params: additional_params,
  )
end

private def transcription_multipart(
  config : Crig::Providers::OpenAI::OpenAIConfig,
  request : Crig::TranscriptionRequest,
  model : String = "whisper-1",
) : Crig::HttpClient::MultipartForm
  encoded = config.transcription(model).encode(request, Crig::Wire::Mode::Unary)
  encoded.body.multipart || raise "a transcription body is multipart"
end

private def transcription_json_body(
  config : Crig::Providers::OpenAI::OpenAIConfig,
  request : Crig::TranscriptionRequest,
  model : String = "whisper-1",
) : JSON::Any
  encoded = config.transcription(model).encode(request, Crig::Wire::Mode::Unary)
  JSON.parse(String.new(encoded.body.bytes || Bytes.empty))
end

describe "OpenAI transcription wire (v0.43)" do
  # Ported from `providers/openai/wire/modality/tests.rs`'s
  # `a_transcription_request_is_multipart`: the model rides in the form
  # everywhere but Azure, and the field order is the order these endpoints
  # have always been sent in.
  it "sends a transcription request as multipart" do
    config = Crig::Providers::OpenAI::OpenAIConfig.new("sk-test")
    request = transcription_request(
      language: "en",
      additional_params: JSON.parse(%({"response_format": "verbose_json"})),
    )

    encoded = config.transcription("whisper-1").encode(request, Crig::Wire::Mode::Unary)
    form = encoded.body.multipart || raise "a transcription body is multipart"

    form.parts.map(&.name).should eq(["model", "file", "language", "response_format"])
    # Crystal's request carries the request target; the host lives with the
    # transport (documented divergence from upstream's full-URI assertion).
    encoded.request.resource.should eq("/v1/audio/transcriptions")
  end

  it "keeps the audio as a file part with the caller's filename" do
    form = transcription_multipart(
      Crig::Providers::OpenAI::OpenAIConfig.new("sk-test"),
      transcription_request(data: Bytes[9_u8, 8_u8, 7_u8], filename: "take.mp3"),
    )

    file = form.parts.find { |part| part.name == "file" }.not_nil!
    file.filename.should eq("take.mp3")
    file.binary_value.should eq(Bytes[9_u8, 8_u8, 7_u8])
  end

  it "addresses Azure's deployment in the URL and leaves the form without a model" do
    config = Crig::Providers::OpenAI::OpenAIConfig
      .with_key(Crig::Providers::OpenAI::Wire::Dialects::AZURE, "azure-key")
      .with_base_url("https://example.openai.azure.com")
      .with_api_version("2024-10-21")

    encoded = config.transcription("my-deployment")
      .encode(transcription_request(language: "en"), Crig::Wire::Mode::Unary)

    encoded.request.resource.should eq(
      "/openai/deployments/my-deployment/audio/translations?api-version=2024-10-21"
    )
    form = encoded.body.multipart || raise "a transcription body is multipart"
    form.parts.map(&.name).should eq(["file", "language"])
    encoded.request.headers["api-key"].should eq("azure-key")
  end

  it "sends OpenRouter's body as JSON with base64 audio under input_audio" do
    config = Crig::Providers::OpenAI::OpenAIConfig
      .with_key(Crig::Providers::OpenAI::Wire::Dialects::OPENROUTER, "sk-or")

    body = transcription_json_body(
      config,
      transcription_request(
        data: Bytes[1_u8, 2_u8, 3_u8],
        filename: "CLIP.MP3",
        language: "en",
        temperature: 0.0,
        additional_params: JSON.parse(%({"provider": {"options": {}}})),
      ),
      model: "openai/whisper-1",
    )

    body["model"].as_s.should eq("openai/whisper-1")
    body["input_audio"]["data"].as_s.should eq(Base64.strict_encode(Bytes[1_u8, 2_u8, 3_u8]))
    # The container is inferred from the extension, case-insensitively.
    body["input_audio"]["format"].as_s.should eq("mp3")
    body["language"].as_s.should eq("en")
    body["temperature"].as_f.should eq(0.0)
    body["provider"]["options"].as_h.should be_empty
  end

  it "refuses OpenRouter's top-level prompt field" do
    config = Crig::Providers::OpenAI::OpenAIConfig
      .with_key(Crig::Providers::OpenAI::Wire::Dialects::OPENROUTER, "sk-or")

    error = expect_raises(Crig::EncodeError, /top-level prompt/) do
      config.transcription("openai/whisper-1")
        .encode(transcription_request(prompt: "ctx"), Crig::Wire::Mode::Unary)
    end
    error.provider_error.kind.should eq(Crig::ErrorKind::Request)
  end

  it "refuses additional parameters that are not a JSON object" do
    request = transcription_request(additional_params: JSON.parse(%([1, 2])))

    multipart_error = expect_raises(Crig::EncodeError, /must be a JSON object/) do
      Crig::Providers::OpenAI::OpenAIConfig.new("sk")
        .transcription("whisper-1")
        .encode(request, Crig::Wire::Mode::Unary)
    end
    multipart_error.provider_error.kind.should eq(Crig::ErrorKind::Request)

    json_error = expect_raises(Crig::EncodeError, /must be a JSON object/) do
      Crig::Providers::OpenAI::OpenAIConfig
        .with_key(Crig::Providers::OpenAI::Wire::Dialects::OPENROUTER, "sk-or")
        .transcription("openai/whisper-1")
        .encode(request, Crig::Wire::Mode::Unary)
    end
    json_error.provider_error.kind.should eq(Crig::ErrorKind::Request)
  end

  it "infers the input-audio container from the filename extension" do
    format = ->(filename : String) do
      transcription_json_body(
        Crig::Providers::OpenAI::OpenAIConfig
          .with_key(Crig::Providers::OpenAI::Wire::Dialects::OPENROUTER, "sk-or"),
        transcription_request(filename: filename),
        model: "openai/whisper-1",
      )["input_audio"]["format"].as_s
    end

    {"clip.mp3", "clip.flac", "clip.m4a", "clip.ogg", "clip.webm", "clip.aac"}.each do |name|
      format.call(name).should eq(File.extname(name).lchop('.'))
    end
    # An unknown or absent extension defaults to wav.
    format.call("clip.opus").should eq("wav")
    format.call("clip").should eq("wav")
  end

  it "decodes a transcript with its normalized usage and the driver's facts" do
    reply = %({"text":"hello world","usage":{"type":"tokens","input_tokens":5,"output_tokens":2,"total_tokens":7}})
    config = Crig::Providers::OpenAI::OpenAIConfig.new("sk-test")
    model = Crig::Driver::Model.new(
      config.transcription("gpt-4o-transcribe"),
      WireSpecLocalTransport.new(
        [Crig::HttpClient::WireFrame.text(reply)],
        request_id: "req-1",
        document: JSON.parse(reply),
      ),
    )

    response = model.call(transcription_request)

    response.text.should eq("hello world")
    response.usage.input_tokens.should eq(5)
    response.usage.output_tokens.should eq(2)
    response.usage.total_tokens.should eq(7)
    response.provider.should eq("openai")
    # The endpoint names no model in its reply, and the driver does not
    # invent one from the wire.
    response.model.should be_nil
    response.provider_request_id.should eq("req-1")
    response.raw.should eq(JSON.parse(reply))
  end
end
