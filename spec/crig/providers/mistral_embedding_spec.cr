require "../../spec_helper"

# Mistral's embedding door (upstream `mistral::from_env()?.embedding(...)`) is
# the shared OpenAI embedding wire on the MISTRAL dialect: the dialect's width
# table, its `output_dimension` field and its refusals are the wire's, so the
# failures a caller sees are `EncodeError`s (before the transport) and a
# `ProviderError` (from it). The hand-rolled adapter that carried its own copies
# of these rules retired with the trait (13D).
private alias MistralClient = Crig::Providers::Mistral::Client
private alias MistralProvider = Crig::Providers::Mistral
private alias MistralWire = Crig::Providers::OpenAI::Wire::Embeddings

describe "Mistral's embedding door" do
  it "reports Mistral Embed's fixed width and Codestral's batch cap" do
    client = MistralClient.new("test-key")
    mistral_embed = client.embedding(MistralProvider::MISTRAL_EMBED)
    codestral = client.embedding(MistralProvider::CODESTRAL_EMBED)

    mistral_embed.capabilities.max_documents.should eq(256)
    mistral_embed.capabilities.ndims.should eq(1024)
    # Codestral Embed's width is configurable, so nothing is declared until the
    # caller asks for one.
    codestral.capabilities.ndims.should eq(0)
  end

  it "sends Codestral's configured width as output_dimension" do
    requests = [] of JSON::Any
    http_server = HTTP::Server.new do |context|
      requests << JSON.parse(context.request.body.not_nil!.gets_to_end)
      context.response.content_type = "application/json"
      context.response.print(%({
        "id":"emb-1","object":"list","model":"codestral-embed",
        "usage":{"completion_tokens":0,"prompt_tokens":1,"total_tokens":1},
        "data":[{"object":"embedding","index":0,"embedding":[#{Array.new(512, 0.0).join(",")}]}]
      }))
    end

    begin
      address = http_server.bind_tcp("127.0.0.1", 0)
    rescue ex : Socket::BindError
      ex.to_s.should contain("Operation not permitted")
      http_server.close
      next
    end
    spawn { http_server.listen }

    client = MistralClient.new("test-key", "http://127.0.0.1:#{address.port}")
    wire = client.config.embedding(MistralProvider::CODESTRAL_EMBED, 512)
      .with_encoding_format(Crig::Providers::OpenAI::EncodingFormat::Float)
    Crig::Driver::Model.new(
      wire,
      Crig::Driver::HttpTransport.new(Crig::HttpClient::Native.new(Crig::HttpClient.origin(client.base_url))),
    ).call(["hello"])

    requests.first["output_dimension"].as_i.should eq(512)
    requests.first["encoding_format"].as_s.should eq("float")
    requests.first["dimensions"]?.should be_nil
    http_server.close
  end

  it "declares Mistral Embed's fixed width without sending dimensions" do
    requests = [] of JSON::Any
    http_server = HTTP::Server.new do |context|
      requests << JSON.parse(context.request.body.not_nil!.gets_to_end)
      context.response.content_type = "application/json"
      context.response.print(%({
        "id":"emb-1","object":"list","model":"mistral-embed",
        "usage":{"completion_tokens":0,"prompt_tokens":1,"total_tokens":1},
        "data":[{"object":"embedding","index":0,"embedding":[0.1]}]
      }))
    end
    begin
      address = http_server.bind_tcp("127.0.0.1", 0)
    rescue ex : Socket::BindError
      ex.to_s.should contain("Operation not permitted")
      http_server.close
      next
    end
    spawn { http_server.listen }

    client = MistralClient.new("test-key", "http://127.0.0.1:#{address.port}")
    client.embedding(MistralProvider::MISTRAL_EMBED).call(["hello"])

    requests.first["output_dimension"]?.should be_nil
    requests.first["dimensions"]?.should be_nil
    http_server.close
  end

  it "preserves a failed reply's status, body and headers" do
    body = %({"message":"slow down"})
    http_server = HTTP::Server.new do |context|
      context.response.status_code = 429
      context.response.headers["Retry-After"] = "20"
      context.response.content_type = "application/json"
      context.response.print(body)
    end
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = MistralClient.new("test-key", "http://127.0.0.1:#{address.port}")
    error = expect_raises(Crig::ProviderError) do
      client.embedding(MistralProvider::MISTRAL_EMBED).call(["hello"])
    end

    error.provider_response_status.should eq(429)
    error.provider_response_body.should eq(body)
    error.provider_response_headers.not_nil!["Retry-After"].should eq("20")
    http_server.close
  end

  it "refuses a width the dialect cannot honour, before the transport" do
    client = MistralClient.new("test-key", "http://127.0.0.1:1")

    fixed_width = expect_raises(Crig::ProviderError) do
      client.embedding(MistralProvider::MISTRAL_EMBED, 512).call(["hello"])
    end
    fixed_width.message.to_s.should contain("output_dimension")

    maximum = expect_raises(Crig::ProviderError) do
      client.embedding(MistralProvider::CODESTRAL_EMBED, 3073).call(["hello"])
    end
    maximum.message.to_s.should contain("output_dimension")
  end

  it "refuses base64 responses and user attribution, before the transport" do
    client = MistralClient.new("test-key", "http://127.0.0.1:1")

    base64 = MistralWire.new(client.config, MistralProvider::MISTRAL_EMBED, 1024)
      .with_encoding_format(Crig::Providers::OpenAI::EncodingFormat::Base64)
    encoding_error = expect_raises(Crig::EncodeError) do
      base64.encode(["hello"], Crig::Wire::Mode::Unary)
    end
    encoding_error.message.to_s.should contain("base64")

    # Mistral's dialect reads no `user` field, so asking for one is refused.
    user_wire = MistralWire.new(client.config, MistralProvider::MISTRAL_EMBED, 1024).with_user("user-123")
    user_error = expect_raises(Crig::EncodeError) do
      user_wire.encode(["hello"], Crig::Wire::Mode::Unary)
    end
    user_error.message.to_s.should contain("user")
  end
end

describe Crig::Providers::Mistral::Usage do
  it "counts Mistral audio prompt tokens as input usage" do
    usage = Crig::Providers::Mistral::Usage.from_json(%({
      "completion_tokens":2,"prompt_tokens":6,"total_tokens":383,
      "prompt_tokens_details":{"audio_tokens":375,"cached_tokens":4}
    }))

    usage.token_usage.not_nil!.input_tokens.should eq(381)
    usage.token_usage.not_nil!.cached_input_tokens.should eq(4)
  end

  it "prefers structured cached tokens and accepts Mistral's singular alias" do
    structured = Crig::Providers::Mistral::Usage.from_json(%({
      "completion_tokens":5,"prompt_tokens":10,"total_tokens":15,
      "num_cached_tokens":2,"prompt_tokens_details":{"cached_tokens":7}
    }))
    fallback = Crig::Providers::Mistral::Usage.from_json(%({
      "completion_tokens":5,"prompt_tokens":10,"total_tokens":15,"num_cached_tokens":2
    }))
    aliased = Crig::Providers::Mistral::Usage.from_json(%({
      "completion_tokens":5,"prompt_tokens":10,"total_tokens":15,
      "prompt_token_details":{"cached_tokens":4}
    }))

    structured.cached_tokens.should eq(7)
    fallback.cached_tokens.should eq(2)
    aliased.cached_tokens.should eq(4)
  end

  it "leaves text-only prompt usage unchanged" do
    usage = Crig::Providers::Mistral::Usage.from_json(%({
      "completion_tokens":2,"prompt_tokens":19,"total_tokens":21,
      "prompt_tokens_details":{"cached_tokens":0}
    }))

    usage.token_usage.not_nil!.input_tokens.should eq(19)
  end

  it "retains Mistral's live service tier" do
    usage = Crig::Providers::Mistral::Usage.from_json(%({
      "completion_tokens":2,"prompt_tokens":6,"total_tokens":8,"service_tier":"standard"
    }))

    usage.service_tier.should eq("standard")
  end
end
