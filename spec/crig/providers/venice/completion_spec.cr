require "../../../spec_helper"

module Crig::Providers::Venice
  describe VeniceParameters do
    it "serializes only explicitly set Venice request fields" do
      params = VeniceParameters.new
        .enable_web_search(WebSearchMode::Auto)
        .disable_thinking(true)

      params.to_json_value.should eq(JSON.parse(%({"enable_web_search":"auto","disable_thinking":true})))
    end

    it "wraps parameters under venice_parameters for additional params" do
      VeniceParameters.new.character_slug("venice").into_additional_params.should eq(
        JSON.parse(%({"venice_parameters":{"character_slug":"venice"}})),
      )
    end

    it "serializes every vendor-supported Venice parameter" do
      params = VeniceParameters.new
        .strip_thinking_response(true)
        .enable_web_scraping(true)
        .enable_x_search(true)
        .enable_web_citations(true)
        .include_search_results_in_stream(true)
        .return_search_results_as_documents(true)
        .include_venice_system_prompt(true)
        .prompt_cache_key("cache-key")

      params.to_json_value.should eq(JSON.parse(%({
        "strip_thinking_response":true,"enable_web_scraping":true,"enable_x_search":true,
        "enable_web_citations":true,"include_search_results_in_stream":true,
        "return_search_results_as_documents":true,"include_venice_system_prompt":true,
        "prompt_cache_key":"cache-key"
      })))
    end
  end

  describe Client do
    it "uses the Venice API base URL and supports the builder" do
      Client.new("dummy-key").base_url.should eq(VENICE_API_BASE_URL)
      Client.builder.api_key("dummy-key").build.base_url.should eq(VENICE_API_BASE_URL)
    end

    it "exposes the OpenAI-compatible embedding builder with requested dimensions" do
      Client.new("dummy-key")
        .embeddings_with_ndims(TEXT_EMBEDDING_BGE_M3, 256)
        .model.ndims.should eq(256)
    end
  end

  describe CompletionResponse do
    it "preserves Venice response blocks alongside OpenAI completion data" do
      response = CompletionResponse.from_json_value(JSON.parse(%({
        "id":"chatcmpl-1","object":"chat.completion","created":0,"model":"qwen3-5-9b",
        "choices":[{"index":0,"message":{"role":"assistant","content":"hi"},"finish_reason":"stop"}],
        "usage":{"prompt_tokens":1,"completion_tokens":1,"total_tokens":2},
        "cost":{"usd":0.00000265,"diem":0.0},
        "venice_parameters":{"enable_web_search":"on","enable_e2ee":true,
          "web_search_citations":[{"title":"Rust","url":"https://example.com","content":"text","date":""}]}
      })))

      response.openai.id.should eq("chatcmpl-1")
      response.cost.not_nil!.diem.should eq(0.0)
      response.web_search_citations.first.title.should eq("Rust")
      response.venice_parameters.not_nil!.parameters.enable_web_search.should eq(WebSearchMode::On)
    end
  end

  describe ImageGenerationResponse do
    it "decodes the first Venice base64 image" do
      response = ImageGenerationResponse.from_json_value(JSON.parse(%({
        "id":"abc","images":["aGVsbG8="],
        "timing":{"inference_duration":1.0,"inferencePreprocessingTime":2.0,"inferenceQueueTime":3.0,"total":6.0}
      })))
      response.to_crig_response.image.should eq("hello".to_slice)
      response.timing.not_nil!.inference_queue_time.should eq(3.0)
    end
  end

  describe ImageGenerationRequest do
    it "uses Venice's native image body" do
      ImageGenerationRequest.new("a red circle", 256, 512).to_json_value(VENICE_SD35).should eq(
        JSON.parse(%({"model":"venice-sd35","prompt":"a red circle","width":256,"height":512})),
      )
    end
  end

  describe AudioGenerationRequest do
    it "uses Venice's default voice when none is supplied" do
      AudioGenerationRequest.new("hello", "", 1.0_f32).to_json_value(TTS_KOKORO)["voice"].as_s.should eq("af_sky")
    end
  end

  describe "native endpoint transport" do
    it "posts Venice's native image body" do
      body = Channel(JSON::Any).new(1)
      server = HTTP::Server.new do |context|
        body.send(JSON.parse(context.request.body.not_nil!.gets_to_end))
        context.response.content_type = "application/json"
        context.response.print %({"id":"abc","images":["aGVsbG8="]})
      end
      address = server.bind_tcp("127.0.0.1", 0)
      spawn { server.listen }

      response = Client.new("key", "http://127.0.0.1:#{address.port}")
        .image_generation_model(VENICE_SD35)
        .image_generation(Crig::ImageGenerationRequest.new("circle", 256, 512))

      response.image.should eq("hello".to_slice)
      body.receive.should eq(JSON.parse(%({"model":"venice-sd35","prompt":"circle","width":256,"height":512})))
      server.close
    end

    it "posts TTS requests with Venice's default voice" do
      body = Channel(JSON::Any).new(1)
      server = HTTP::Server.new do |context|
        body.send(JSON.parse(context.request.body.not_nil!.gets_to_end))
        context.response.print("audio-bytes")
      end
      address = server.bind_tcp("127.0.0.1", 0)
      spawn { server.listen }

      response = Client.new("key", "http://127.0.0.1:#{address.port}")
        .audio_generation_model(TTS_KOKORO)
        .audio_generation(Crig::AudioGenerationRequest.new("hello", "", 1.0_f32))

      response.audio.should eq("audio-bytes".to_slice)
      body.receive.should eq(JSON.parse(%({"model":"tts-kokoro","input":"hello","voice":"af_sky","speed":1.0})))
      server.close
    end

    it "preserves Venice image endpoint failures" do
      server = HTTP::Server.new do |context|
        context.response.status = HTTP::Status::NOT_FOUND
        context.response.content_type = "application/json"
        context.response.print(%({"error":"Specified model not found: nope"}))
      end
      address = server.bind_tcp("127.0.0.1", 0)
      spawn { server.listen }

      error = expect_raises(Crig::ImageGenerationError) do
        Client.new("key", "http://127.0.0.1:#{address.port}")
          .image_generation_model(VENICE_SD35)
          .image_generation(Crig::ImageGenerationRequest.new("circle", 256, 256))
      end

      error.provider_response_status.should eq(404)
      error.provider_response_body.should eq(%({"error":"Specified model not found: nope"}))
      server.close
    end

    it "routes slash-containing ASR model ids through the multipart model field" do
      received = Channel({String, String}).new(1)
      server = HTTP::Server.new do |context|
        received.send({context.request.path, context.request.body.not_nil!.gets_to_end})
        context.response.content_type = "application/json"
        context.response.print(%({"text":"Rig speaks"}))
      end
      address = server.bind_tcp("127.0.0.1", 0)
      spawn { server.listen }

      response = Client.new("key", "http://127.0.0.1:#{address.port}")
        .transcription_model(WHISPER_LARGE_V3)
        .transcription(Crig::TranscriptionRequest.new(Bytes[1, 2, 3], "audio.mp3"))

      response.text.should eq("Rig speaks")
      path, body = received.receive
      path.should eq("/audio/transcriptions")
      body.should contain(WHISPER_LARGE_V3)
      server.close
    end

    it "lists Venice model ids and ownership" do
      server = HTTP::Server.new do |context|
        context.request.path.should eq("/models")
        context.response.content_type = "application/json"
        context.response.print(%({"data":[{"id":"qwen","owned_by":"venice"}]}))
      end
      address = server.bind_tcp("127.0.0.1", 0)
      spawn { server.listen }

      models = Client.new("key", "http://127.0.0.1:#{address.port}").list_models

      models.data.first.id.should eq("qwen")
      models.data.first.owned_by.should eq("venice")
      server.close
    end
  end
end
