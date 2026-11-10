require "../../../spec_helper"

describe Crig::Providers::OpenAI::ImageGenerationModel do
  it "posts image generation requests and decodes the returned base64 image" do
    encoded = Base64.strict_encode("png-bytes")
    server = FakeOpenAIImageGenerationServer.new do |_request|
      {
        content_type: "application/json",
        body:         %({"created":1,"data":[{"b64_json":"#{encoded}"}]}),
        status_code:  nil,
      }
    end
    http_server = server.http_server
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = Crig::Providers::OpenAI::Client.new("test-key", "http://127.0.0.1:#{address.port}/v1")
    response = client.image_generation_model(Crig::Providers::OpenAI::DALL_E_3)
      .image_generation(Crig::ImageGenerationRequest.new("A cat", 1024, 1024))

    String.new(response.image).should eq("png-bytes")
    response.raw["created"].as_i.should eq(1)
    response.provider.should eq("openai")

    posted = server.requests.first
    posted["model"].as_s.should eq(Crig::Providers::OpenAI::DALL_E_3)
    posted["prompt"].as_s.should eq("A cat")
    posted["size"].as_s.should eq("1024x1024")
    posted["response_format"]?.should be_nil

    http_server.close
  end

  it "omits response_format for gpt-image-1 and merges additional params" do
    encoded = Base64.strict_encode("img")
    server = FakeOpenAIImageGenerationServer.new do |_request|
      {
        content_type: "application/json",
        body:         %({"created":1,"data":[{"b64_json":"#{encoded}"}]}),
        status_code:  nil,
      }
    end
    http_server = server.http_server
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = Crig::Providers::OpenAI::Client.new("test-key", "http://127.0.0.1:#{address.port}/v1")
    request = client.image_generation_model(Crig::Providers::OpenAI::GPT_IMAGE_1)
      .image_generation_request
      .prompt("A tree")
      .width(512)
      .height(768)
      .additional_params(JSON.parse(%({"quality":"high"})))
      .build

    client.image_generation_model(Crig::Providers::OpenAI::GPT_IMAGE_1).image_generation(request)

    posted = server.requests.first
    posted["response_format"]?.should be_nil
    posted["quality"].as_s.should eq("high")
    posted["size"].as_s.should eq("512x768")

    http_server.close
  end

  it "surfaces provider errors for non-success responses" do
    server = FakeOpenAIImageGenerationServer.new do |_request|
      {
        content_type: "application/json",
        body:         "invalid request",
        status_code:  400,
      }
    end
    http_server = server.http_server
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = Crig::Providers::OpenAI::Client.new("test-key", "http://127.0.0.1:#{address.port}/v1")

    error = expect_raises(Crig::ProviderError) do
      client.image_generation_model(Crig::Providers::OpenAI::DALL_E_2)
        .image_generation(Crig::ImageGenerationRequest.new("A dog", 256, 256))
    end

    error.kind.should eq(Crig::ErrorKind::ProviderResponse)
    error.provider_response_status.should eq(400)
    error.provider_response_body.should eq("invalid request")
    http_server.close
  end
end
