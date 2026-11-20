require "../../spec_helper"

# An embedding model as a handler (upstream `serve::adapters::ModelAdapter<
# Embedding>`, #2538): it embeds texts and refuses images, because a model's
# wire embeds one modality.
private alias ServeEmbeddingAdapter = Crig::Serve::EmbeddingModelAdapter
private alias ServeDispatch = Crig::Serve::Dispatch
private alias ServeId = Crig::Effect::EffectId
private alias ServeKind = Crig::Effect::EffectKind

private def embedding_reply_body : Bytes
  (%({"object":"list","data":[{"object":"embedding","index":0,) +
    %("embedding":[0.5,-0.25]},{"object":"embedding","index":1,) +
    %("embedding":[0.125,0.0]}],"model":"text-embedding-3-small",) +
    %("usage":{"prompt_tokens":2,"total_tokens":2}})).to_slice
end

private def embedding_adapter(
  client : HttpTransportSpecClient,
  label : String = "text-embedding-3-small",
) : ServeEmbeddingAdapter
  model = Crig::Driver::Model.new(
    Crig::Providers::OpenAI::OpenAIConfig.with_key(
      Crig::Providers::OpenAI::Wire::Dialects::OPENAI,
      "test-key",
    ).embedding("text-embedding-3-small"),
    Crig::Driver::HttpTransport.new(client),
  ).erase
  ServeEmbeddingAdapter.new(label, model)
end

private def embedding_dispatch : ServeDispatch
  ServeDispatch.new(ServeId.from_raw(1_u64), false)
end

describe Crig::Serve::EmbeddingModelAdapter do
  it "advertises a text embedding model" do
    client = HttpTransportSpecClient.new(body: embedding_reply_body)
    model = Crig::Driver::Model.new(
      Crig::Providers::OpenAI::OpenAIConfig.with_key(
        Crig::Providers::OpenAI::Wire::Dialects::OPENAI,
        "test-key",
      ).embedding("text-embedding-3-small"),
      Crig::Driver::HttpTransport.new(client),
    ).erase
    adapter = ServeEmbeddingAdapter.new("text-embedding-3-small", model)

    descriptor = adapter.descriptor
    descriptor.key.as_str.should eq("embed:text-embedding-3-small")
    descriptor.family.kind.embed?.should be_true
    descriptor.family.model.should eq("text-embedding-3-small")
    descriptor.family.max_documents.should eq(model.capabilities.max_documents)
    descriptor.family.dims.should eq(model.capabilities.ndims)
    descriptor.family.modality.should eq(Crig::Effect::EmbedModality::Text)
  end

  it "embeds the texts an effect carries" do
    client = HttpTransportSpecClient.new(body: embedding_reply_body)
    adapter = embedding_adapter(client)

    reply = adapter.serve(
      ServeKind.embed(Crig::Effect::EmbedInputs.texts(["first", "second"])),
      embedding_dispatch,
    )

    answer = reply.into_outcome.as(Crig::Effect::Outcome)
    answer.kind.embeddings?.should be_true
    texts = answer.embeddings
    raise "expected a text embedding answer" unless texts
    response = texts.texts
    raise "expected a text embedding response" unless response
    response.embeddings.map(&.vec).should eq([[0.5, -0.25], [0.125, 0.0]])
  end

  # The model's wire embeds one modality, so the other is refused rather than
  # sent to a wire that would answer nonsense.
  it "refuses images" do
    adapter = embedding_adapter(HttpTransportSpecClient.new(body: embedding_reply_body))

    reply = adapter.serve(
      ServeKind.embed(Crig::Effect::EmbedInputs.images([Bytes[1_u8, 2_u8]])),
      embedding_dispatch,
    )

    report = reply.into_outcome.as(Crig::ErrorReport)
    report.kind.should eq(Crig::ErrorKind::HandlerUnavailable)
    report.message.should eq("a text embedding handler cannot embed images")
  end

  it "refuses an effect of another family" do
    adapter = embedding_adapter(HttpTransportSpecClient.new(body: embedding_reply_body))

    reply = adapter.serve(ServeKind.custom("other", JSON.parse(%(null))), embedding_dispatch)

    report = reply.into_outcome.as(Crig::ErrorReport)
    report.kind.should eq(Crig::ErrorKind::HandlerUnavailable)
    report.message.should eq("a embed handler cannot serve a `other` effect")
  end
end
