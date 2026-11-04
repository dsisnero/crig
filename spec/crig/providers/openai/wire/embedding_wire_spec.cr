require "../../../../spec_helper"

# Characterization of `providers/openai/wire/modality.rs`'s embedding and model
# listing wires (upstream #2538): the dialect decides the width field, the
# batch limit and whether usage is guaranteed, and the operation's fold zips a
# reply's vectors onto the documents the request carried.
describe "OpenAI embeddings and models wires (v0.43)" do
  documents = OpenAIWireSpec::DOCUMENTS

  it "zips a recorded reply onto the inputs the request carried" do
    vector = Array.new(1536) { |index| index.to_f / 1536 }
    reply = JSON.build do |json|
      json.object do
        json.field "object", "list"
        json.field "model", "text-embedding-3-small"
        json.field "data" do
          json.array do
            documents.size.times do |index|
              json.object do
                json.field "object", "embedding"
                json.field "index", index
                json.field "embedding" do
                  json.array { vector.each { |value| json.number(value) } }
                end
              end
            end
          end
        end
        json.field "usage" do
          json.object do
            json.field "prompt_tokens", 8
            json.field "total_tokens", 8
          end
        end
      end
    end
    model = Crig::Driver::Model.new(
      OpenAIWireSpec.wire(
        Crig::Providers::OpenAI::Wire::Dialects::OPENAI,
        Crig::Providers::OpenAI::TEXT_EMBEDDING_3_SMALL,
      ),
      WireSpecLocalTransport.new([Crig::HttpClient::WireFrame.text(reply)]),
    )

    response = model.call(documents)

    response.embeddings.map(&.document).should eq(documents)
    response.embeddings.all? { |embedding| embedding.vec.size == 1536 }.should be_true
    response.provider.should eq("openai")
    response.model.should eq(Crig::Providers::OpenAI::TEXT_EMBEDDING_3_SMALL)
    response.usage.input_tokens.should_not be_nil
  end

  it "fails a reply whose vector count cannot pair up with the inputs" do
    reply = %({"object":"list","model":"m","data":[{"object":"embedding","index":0,"embedding":[0.5]}],"usage":{"prompt_tokens":1,"total_tokens":1}})
    model = Crig::Driver::Model.new(
      OpenAIWireSpec.wire(
        Crig::Providers::OpenAI::Wire::Dialects::OPENAI,
        Crig::Providers::OpenAI::TEXT_EMBEDDING_3_SMALL,
      ),
      WireSpecLocalTransport.new([Crig::HttpClient::WireFrame.text(reply)]),
    )

    error = expect_raises(Crig::ProviderError) { model.call(documents) }

    error.kind.should eq(Crig::ErrorKind::Response)
    error.message.as(String).should contain("1")
    error.message.as(String).should contain("3")
  end

  it "resolves an unstated width from the model table" do
    width = ->(name : String, ndims : Int32?) do
      OpenAIWireSpec.body_of(
        OpenAIWireSpec.wire(Crig::Providers::OpenAI::Wire::Dialects::OPENAI, name, ndims)
          .encode(documents, Crig::Wire::Mode::Unary)
      )["dimensions"]?
    end

    # The documented width, with the caller naming none.
    width.call(Crig::Providers::OpenAI::TEXT_EMBEDDING_3_SMALL, nil).should eq(OpenAIWireSpec.json("1536"))
    width.call(Crig::Providers::OpenAI::TEXT_EMBEDDING_3_LARGE, nil).should eq(OpenAIWireSpec.json("3072"))
    # The caller's width wins over the table's.
    width.call(Crig::Providers::OpenAI::TEXT_EMBEDDING_3_SMALL, 512).should eq(OpenAIWireSpec.json("512"))
    # A model absent from every table resolves to the unknown sentinel.
    width.call("some-compatible-embedder", nil).should be_nil
    # And OpenAI's legacy Ada model rejects the field outright.
    width.call(Crig::Providers::OpenAI::TEXT_EMBEDDING_ADA_002, nil).should be_nil
  end

  it "sends a requested width as the recorded request does" do
    body = OpenAIWireSpec.body_of(
      OpenAIWireSpec.wire(
        Crig::Providers::OpenAI::Wire::Dialects::OPENAI,
        Crig::Providers::OpenAI::TEXT_EMBEDDING_3_SMALL,
        512,
      ).encode(documents, Crig::Wire::Mode::Unary)
    )

    body.should eq(OpenAIWireSpec.json({
      "input"      => documents,
      "model"      => Crig::Providers::OpenAI::TEXT_EMBEDDING_3_SMALL,
      "dimensions" => 512,
    }.to_json))
  end

  it "lets the dialect decide the width field" do
    width_field = ->(dialect : Crig::Providers::OpenAI::Wire::Dialect, name : String) do
      body = OpenAIWireSpec.body_of(
        OpenAIWireSpec.wire(dialect, name, 256).encode(documents, Crig::Wire::Mode::Unary)
      )
      ["dimensions", "output_dimension"].find { |field| body[field]? }
    end

    width_field.call(Crig::Providers::OpenAI::Wire::Dialects::OPENAI, "text-embedding-3-small").should eq("dimensions")
    width_field.call(Crig::Providers::OpenAI::Wire::Dialects::MISTRAL, "codestral-embed").should eq("output_dimension")
    width_field.call(Crig::Providers::OpenAI::Wire::Dialects::LLAMACPP, "nomic-embed").should be_nil
    width_field.call(
      Crig::Providers::OpenAI::Wire::Dialects::OPENAI,
      Crig::Providers::OpenAI::TEXT_EMBEDDING_ADA_002,
    ).should be_nil
  end

  it "sends no model field for a dialect that addresses a deployment in the URL" do
    encoded = OpenAIWireSpec.config(Crig::Providers::OpenAI::Wire::Dialects::AZURE)
      .with_base_url("https://example.openai.azure.com")
      .with_api_version("2024-10-21")
      .embedding("my-deployment")
      .encode(documents, Crig::Wire::Mode::Unary)

    # Crystal's request carries the request target; the host lives with the
    # transport (documented divergence from upstream's full-URI assertion).
    encoded.request.resource.should eq(
      "/openai/deployments/my-deployment/embeddings?api-version=2024-10-21"
    )
    OpenAIWireSpec.config(Crig::Providers::OpenAI::Wire::Dialects::AZURE)
      .with_base_url("https://example.openai.azure.com")
      .with_api_version("2024-10-21")
      .uri("/embeddings", "my-deployment")
      .should eq("https://example.openai.azure.com/openai/deployments/my-deployment/embeddings?api-version=2024-10-21")
    OpenAIWireSpec.body_of(encoded)["model"]?.should be_nil
  end

  it "fails a usage-less reply on a dialect that requires usage" do
    reply = %({"object":"list","model":"m","data":[{"object":"embedding","index":0,"embedding":[0.5]}]})
    model = Crig::Driver::Model.new(
      OpenAIWireSpec.wire(
        Crig::Providers::OpenAI::Wire::Dialects::OPENAI,
        Crig::Providers::OpenAI::TEXT_EMBEDDING_3_SMALL,
      ),
      WireSpecLocalTransport.new([Crig::HttpClient::WireFrame.text(reply)]),
    )

    error = expect_raises(Crig::ProviderError) { model.call(["one"]) }
    error.kind.should eq(Crig::ErrorKind::Response)
    error.message.as(String).should contain("openai embedding response omitted required usage")

    # Together does not guarantee it, so the same reply succeeds there.
    together = Crig::Driver::Model.new(
      OpenAIWireSpec.wire(
        Crig::Providers::OpenAI::Wire::Dialects::TOGETHER,
        "togethercomputer/m2-bert-80M-8k-retrieval",
      ),
      WireSpecLocalTransport.new([Crig::HttpClient::WireFrame.text(reply)]),
    ).call(["one"])
    together.embeddings.size.should eq(1)
  end

  it "decodes a recorded model listing" do
    reply = %({"object":"list","data":[{"id":"gpt-4o"},{"id":"text-embedding-3-small"}]})
    models = Crig::Driver::Model.new(
      Crig::Providers::OpenAI::OpenAIConfig.new("k").models,
      WireSpecLocalTransport.new([Crig::HttpClient::WireFrame.text(reply)]),
    ).list

    models.map(&.id).should eq(["gpt-4o", "text-embedding-3-small"])
  end

  it "keeps the limits a dialect reports for a listing entry" do
    reply = %({"object":"list","data":[{"id":"llama-3.3-70b","object":"model","created":1,"owned_by":"Meta","context_window":131072,"max_completion_tokens":32768}]})
    models = Crig::Driver::Model.new(
      OpenAIWireSpec.config(Crig::Providers::OpenAI::Wire::Dialects::GROQ).models,
      WireSpecLocalTransport.new([Crig::HttpClient::WireFrame.text(reply)]),
    ).list

    entry = models.to_a.first
    entry.id.should eq("llama-3.3-70b")
    entry.owned_by.should eq("Meta")
    entry.context_length.should eq(131_072)
    entry.max_output_tokens.should eq(32_768)
  end

  it "supplies a dialect width table's default and suppresses the field at it" do
    unasked = OpenAIWireSpec.wire(
      Crig::Providers::OpenAI::Wire::Dialects::DOUBLEWORD,
      Crig::Providers::Doubleword::QWEN3_EMBEDDING_8B,
    )
    unasked.describe.capabilities.ndims.should eq(4096)

    # At the native width the field is redundant: the model emits 4096
    # unasked, so the vector is identical either way.
    [unasked, unasked.with_ndims(4096)].each do |wire|
      OpenAIWireSpec.body_of(wire.encode(documents, Crig::Wire::Mode::Unary))["dimensions"]?.should be_nil
    end

    # A truncating width is a real request and goes out.
    truncating = OpenAIWireSpec.wire(
      Crig::Providers::OpenAI::Wire::Dialects::DOUBLEWORD,
      Crig::Providers::Doubleword::QWEN3_EMBEDDING_8B,
      512,
    )
    OpenAIWireSpec.body_of(truncating.encode(documents, Crig::Wire::Mode::Unary))["dimensions"]
      .should eq(OpenAIWireSpec.json("512"))

    # Mistral's fixed-width model is the same mechanism with a different table.
    mistral = OpenAIWireSpec.wire(
      Crig::Providers::OpenAI::Wire::Dialects::MISTRAL,
      Crig::Providers::Mistral::MISTRAL_EMBED,
    )
    mistral.describe.capabilities.ndims.should eq(1024)
    OpenAIWireSpec.body_of(mistral.encode(documents, Crig::Wire::Mode::Unary))["output_dimension"]?.should be_nil
  end

  it "refuses a width the dialect cannot honour before the request is built" do
    refusal = ->(dialect : Crig::Providers::OpenAI::Wire::Dialect, name : String, ndims : Int32) do
      error = expect_raises(Crig::EncodeError) do
        OpenAIWireSpec.wire(dialect, name, ndims).encode(documents, Crig::Wire::Mode::Unary)
      end
      error.message.as(String)
    end

    refusal.call(
      Crig::Providers::OpenAI::Wire::Dialects::DOUBLEWORD,
      Crig::Providers::Doubleword::QWEN3_EMBEDDING_8B,
      0,
    ).should eq("RequestError: doubleword embeddings require `dimensions` to be greater than zero")
    [8192, 31].each do |width|
      refusal.call(
        Crig::Providers::OpenAI::Wire::Dialects::DOUBLEWORD,
        Crig::Providers::Doubleword::QWEN3_EMBEDDING_8B,
        width,
      ).should eq("RequestError: doubleword embeddings require `dimensions` to be between 32 and 4096")
    end

    refusal.call(
      Crig::Providers::OpenAI::Wire::Dialects::MISTRAL,
      Crig::Providers::Mistral::CODESTRAL_EMBED,
      3073,
    ).should eq("RequestError: mistral embeddings require `output_dimension` to be at most 3072 for Codestral Embed")
    refusal.call(
      Crig::Providers::OpenAI::Wire::Dialects::MISTRAL,
      Crig::Providers::Mistral::MISTRAL_EMBED,
      512,
    ).should eq("RequestError: mistral embeddings do not support the `output_dimension` parameter")

    # Rig polices only the range it has a table for: an undocumented model's
    # width is the caller's to name, and goes out unvalidated.
    unknown = OpenAIWireSpec.wire(
      Crig::Providers::OpenAI::Wire::Dialects::DOUBLEWORD,
      "Qwen/Qwen4-Unreleased",
      8192,
    )
    unknown.describe.capabilities.ndims.should eq(8192)
    OpenAIWireSpec.body_of(unknown.encode(documents, Crig::Wire::Mode::Unary))["dimensions"]
      .should eq(OpenAIWireSpec.json("8192"))
  end

  it "leaves a table-supplied width out of the declaration" do
    unasked = OpenAIWireSpec.wire(
      Crig::Providers::OpenAI::Wire::Dialects::DOUBLEWORD,
      Crig::Providers::Doubleword::QWEN3_EMBEDDING_8B,
    )
    unasked.describe.capabilities.ndims.should eq(4096)
    unasked.describe.capabilities.declared.should be_nil

    # Declaring the same number is a different fact, and is recorded as one.
    unasked.with_ndims(4096).describe.capabilities.declared.should eq(4096)
  end
end
