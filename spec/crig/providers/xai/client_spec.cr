require "../../../spec_helper"

describe "xAI vendor client" do
  it "constructs the shared client on the xAI dialect" do
    client = Crig::Providers::XAI.new("dummy-key")

    client.base_url.should eq("https://api.x.ai")
  end

  it "supports shared secret constructors and agent builders" do
    auth_client = Crig::Providers::XAI.new(Crig::Wire::Secret.new("dummy-key"))
    auth_client.api_key.token.should eq("dummy-key")

    agent = auth_client.agent(Crig::Providers::XAI::GROK_3_MINI)
      .name("assistant")
      .build
    agent.model.model.should eq(Crig::Providers::XAI::GROK_3_MINI)

    request = auth_client.completion_model(Crig::Providers::XAI::GROK_3)
      .completion_request("hello")
      .build
    request.model.should eq(Crig::Providers::XAI::GROK_3)
  end

  it "supports xai completion-model with_model helpers" do
    client = Crig::Providers::XAI.new("dummy-key")

    class_level = Crig::Providers::OpenAI::CompletionModel.with_model(client, Crig::Providers::XAI::GROK_3)
    class_level.client.should eq(client)
    class_level.model.should eq(Crig::Providers::XAI::GROK_3)

    instance_level = class_level.with_model(Crig::Providers::XAI::GROK_3_MINI)
    instance_level.client.should eq(client)
    instance_level.model.should eq(Crig::Providers::XAI::GROK_3_MINI)
    instance_level.with_strict_tools.strict_tools?.should be_true
  end

  it "keeps structured output separate from tool composition" do
    client = Crig::Providers::XAI.new("dummy-key")

    client.completion_model(Crig::Providers::XAI::GROK_4)
      .composes_native_output_with_tools?.should be_false
  end

  it "exposes xai audio and image generation model helpers" do
    client = Crig::Providers::XAI.new("dummy-key")

    client.audio_generation(Crig::Providers::XAI::TTS_1).id.should eq(Crig::Providers::XAI::TTS_1)
    client.image_generation(Crig::Providers::XAI::GROK_IMAGINE_IMAGE).id.should eq(Crig::Providers::XAI::GROK_IMAGINE_IMAGE)
  end

  it "posts xai responses requests and parses the returned response" do
    server = FakeOpenAIChatServer.new do |_request|
      {
        content_type: "application/json",
        # A Responses reply states its `object` and `status`; the wire's
        # decoder validates them.
        body: %({
          "id":"resp_xai",
          "object":"response",
          "created_at":1700000000,
          "status":"completed",
          "model":"grok-3",
          "output":[
            {
              "type":"message",
              "id":"msg_xai",
              "role":"assistant",
              "status":"completed",
              "content":[{"type":"output_text","text":"xai answer"}]
            }
          ],
          "usage":{"input_tokens":2,"output_tokens":1,"total_tokens":3}
        }),
      }
    end
    http_server = server.http_server
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = Crig::Providers::XAI.new("test-key").config.with_base_url("http://127.0.0.1:#{address.port}").client
    response = client.completion_model(Crig::Providers::XAI::GROK_3)
      .completion(Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hello").build)

    response.choice.first.text.not_nil!.text.should eq("xai answer")
    posted = server.requests.first
    posted["model"].as_s.should eq(Crig::Providers::XAI::GROK_3)
    posted["input"].as_a.first["type"].as_s.should eq("message")

    http_server.close
  end

  it "sets stream without requiring additional parameters" do
    requests = [] of JSON::Any
    http_server = HTTP::Server.new do |context|
      requests << JSON.parse(context.request.body.not_nil!.gets_to_end)
      context.response.content_type = "text/event-stream"
      context.response.print("data: [DONE]\n\n")
    end
    begin
      address = http_server.bind_tcp("127.0.0.1", 0)
    rescue ex : Socket::BindError
      ex.to_s.should contain("Operation not permitted")
      http_server.close
      next
    end
    spawn { http_server.listen }

    client = Crig::Providers::XAI.new("test-key").config.with_base_url("http://127.0.0.1:#{address.port}").client
    # The request states `stream: true` with no `additional_params`; the reply
    # ends without a terminal record, which the wire reports as truncation.
    expect_raises(Crig::ProviderError) do
      client.completion_model(Crig::Providers::XAI::GROK_4)
        .stream(Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hello").build).finish
    end

    requests.first["stream"].as_bool.should be_true
    http_server.close
  end

  it "posts xai audio generation requests and returns binary audio bytes" do
    server = FakeXAIAudioGenerationServer.new do |_request|
      {
        content_type: "application/octet-stream",
        body:         "audio-bytes",
        status_code:  nil,
      }
    end
    http_server = server.http_server
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = Crig::Providers::XAI.new("test-key").config.with_base_url("http://127.0.0.1:#{address.port}").client
    response = client.audio_generation(Crig::Providers::XAI::TTS_1)
      .call(Crig::AudioGenerationRequest.new("hello", "", 1.0_f32, JSON.parse(%({"speaker":"narrator"}))))

    String.new(response.audio).should eq("audio-bytes")
    # A byte-only reply keeps no provider document.
    response.raw.raw.should be_nil

    posted = server.requests.first
    posted["text"].as_s.should eq("hello")
    posted["voice_id"].as_s.should eq("eve")
    posted["language"].as_s.should eq("en")
    posted["speaker"].as_s.should eq("narrator")

    http_server.close
  end

  it "preserves non-success xai audio status, body, and headers" do
    http_server = HTTP::Server.new do |context|
      context.response.status_code = 503
      context.response.headers["Retry-After"] = "20"
      context.response.content_type = "application/json"
      context.response.print(%({"error":"boom","code":"503"}))
    end
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = Crig::Providers::XAI.new("test-key").config.with_base_url("http://127.0.0.1:#{address.port}").client
    error = expect_raises(Crig::ProviderError) do
      client.audio_generation(Crig::Providers::XAI::TTS_1)
        .call(Crig::AudioGenerationRequest.new("hello", "eve", 1.0_f32))
    end

    error.kind.should eq(Crig::ErrorKind::ProviderResponse)
    error.provider_response_status.should eq(503)
    error.provider_response_body.should eq(%({"error":"boom","code":"503"}))
    error.provider_response_headers.not_nil!["Retry-After"].should eq("20")
    http_server.close
  end

  it "posts xai image generation requests and decodes base64 image bytes" do
    encoded = Base64.strict_encode("png-bytes")
    server = FakeXAIImageGenerationServer.new do |_request|
      {
        content_type: "application/json",
        body:         %({"data":[{"b64_json":"#{encoded}"}]}),
        status_code:  nil,
      }
    end
    http_server = server.http_server
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = Crig::Providers::XAI.new("test-key").config.with_base_url("http://127.0.0.1:#{address.port}").client
    response = client.image_generation(Crig::Providers::XAI::GROK_IMAGINE_IMAGE)
      .call(Crig::ImageGenerationRequest.new("A cat", 1024, 1024, JSON.parse(%({"style":"comic"}))))

    String.new(response.image).should eq("png-bytes")
    # The port stamps the reply document onto every wire response.
    response.raw["data"].as_a.size.should eq(1)

    posted = server.requests.first
    posted["model"].as_s.should eq(Crig::Providers::XAI::GROK_IMAGINE_IMAGE)
    posted["prompt"].as_s.should eq("A cat")
    posted["response_format"].as_s.should eq("b64_json")
    posted["style"].as_s.should eq("comic")

    http_server.close
  end

  it "preserves non-success xai image status, body, and headers" do
    http_server = HTTP::Server.new do |context|
      context.response.status_code = 503
      context.response.headers["Retry-After"] = "20"
      context.response.content_type = "application/json"
      context.response.print(%({"error":"boom","code":"503"}))
    end
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = Crig::Providers::XAI.new("test-key").config.with_base_url("http://127.0.0.1:#{address.port}").client
    error = expect_raises(Crig::ProviderError) do
      client.image_generation(Crig::Providers::XAI::GROK_IMAGINE_IMAGE)
        .call(Crig::ImageGenerationRequest.new("draw", 256, 256))
    end

    error.kind.should eq(Crig::ErrorKind::ProviderResponse)
    error.provider_response_status.should eq(503)
    error.provider_response_body.should eq(%({"error":"boom","code":"503"}))
    error.provider_response_headers.not_nil!["Retry-After"].should eq("20")
    http_server.close
  end
end
