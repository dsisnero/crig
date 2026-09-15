require "../../spec_helper"

describe Crig::Providers::Mistral::EmbeddingModel do
  it "uses Mistral's embedding batch cap and fixed mistral-embed width" do
    client = Crig::Providers::Mistral::Client.new("test-key")
    mistral_embed = client.embedding_model(Crig::Providers::Mistral::MISTRAL_EMBED)
    codestral = client.embedding_model(Crig::Providers::Mistral::CODESTRAL_EMBED)

    mistral_embed.max_documents.should eq(256)
    mistral_embed.ndims.should eq(1024)
    codestral.ndims.should eq(0)
  end

  it "sends Codestral's configured width as output_dimension" do
    requests = [] of JSON::Any
    http_server = HTTP::Server.new do |context|
      requests << JSON.parse(context.request.body.not_nil!.gets_to_end)
      context.response.content_type = "application/json"
      context.response.print(%({
        "id":"emb-1","object":"list","model":"codestral-embed",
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

    client = Crig::Providers::Mistral::Client.new("test-key", "http://127.0.0.1:#{address.port}")
    client.embedding_model_with_ndims(Crig::Providers::Mistral::CODESTRAL_EMBED, 512)
      .encoding_format(Crig::Providers::OpenAI::EncodingFormat::Float)
      .embed_texts(["hello"])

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

    client = Crig::Providers::Mistral::Client.new("test-key", "http://127.0.0.1:#{address.port}")
    client.embedding_model(Crig::Providers::Mistral::MISTRAL_EMBED).embed_texts(["hello"])

    requests.first["output_dimension"]?.should be_nil
    requests.first["dimensions"]?.should be_nil
    http_server.close
  end

  it "preserves failed embedding status, body, and headers" do
    http_server = HTTP::Server.new do |context|
      context.response.status_code = 429
      context.response.headers["Retry-After"] = "20"
      context.response.content_type = "application/json"
      context.response.print(%({"message":"slow down"}))
    end
    address = http_server.bind_tcp("127.0.0.1", 0)
    spawn { http_server.listen }

    client = Crig::Providers::Mistral::Client.new("test-key", "http://127.0.0.1:#{address.port}")
    error = expect_raises(Crig::Embeddings::EmbeddingError) do
      client.embedding_model(Crig::Providers::Mistral::MISTRAL_EMBED).embed_texts(["hello"])
    end

    error.kind.http_error?.should be_true
    error.provider_response_status.should eq(429)
    error.provider_response_body.should eq(%({"message":"slow down"}))
    error.provider_response_headers.not_nil!["Retry-After"].should eq("20")
    http_server.close
  end

  it "rejects unsupported Mistral embedding dimensions before transport" do
    client = Crig::Providers::Mistral::Client.new("test-key", "http://127.0.0.1:1")

    fixed_width_error = expect_raises(Crig::Embeddings::EmbeddingError) do
      client.embedding_model_with_ndims(Crig::Providers::Mistral::MISTRAL_EMBED, 512).embed_texts(["hello"])
    end
    fixed_width_error.kind.unsupported_parameter?.should be_true

    maximum_error = expect_raises(Crig::Embeddings::EmbeddingError) do
      client.embedding_model_with_ndims(Crig::Providers::Mistral::CODESTRAL_EMBED, 3073).embed_texts(["hello"])
    end
    maximum_error.kind.invalid_parameter_value?.should be_true
  end

  it "rejects base64 responses and user attribution before transport" do
    client = Crig::Providers::Mistral::Client.new("test-key", "http://127.0.0.1:1")

    encoding_error = expect_raises(Crig::Embeddings::EmbeddingError) do
      client.embedding_model(Crig::Providers::Mistral::MISTRAL_EMBED)
        .encoding_format(Crig::Providers::OpenAI::EncodingFormat::Base64)
        .embed_texts(["hello"])
    end
    encoding_error.kind.unsupported_response_encoding?.should be_true
    encoding_error.provider.should eq("mistral")

    user_error = expect_raises(Crig::Embeddings::EmbeddingError) do
      client.embedding_model(Crig::Providers::Mistral::MISTRAL_EMBED)
        .user("user-123")
        .embed_texts(["hello"])
    end
    user_error.kind.unsupported_parameter?.should be_true
    user_error.parameter.should eq("user")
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
