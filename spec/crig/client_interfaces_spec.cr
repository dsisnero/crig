require "../spec_helper"
describe Crig::VerifyClient, tags: %w[verify client] do
  it "verifies through the concrete client interface" do
    client = SuccessfulVerifyClient.new

    client.verify

    client.verified?.should be_true
  end

  it "surfaces a refused credential as the unified verdict" do
    client = FailingVerifyClient.new

    expect_raises(Crig::ProviderError, /invalid authentication/) do
      client.verify
    end
  end

  it "verifies asynchronously through the concrete client interface" do
    client = SuccessfulVerifyClient.new

    client.verify_async.receive.unwrap

    client.verified?.should be_true
  end
end

describe Crig::VerifyClientDyn, tags: %w[verify client_dyn] do
  it "supports the dynamic verification interface" do
    client = SuccessfulVerifyClient.new.as(Crig::VerifyClientDyn)

    client.verify
  end

  it "supports asynchronous dynamic verification" do
    client = SuccessfulVerifyClient.new.as(Crig::VerifyClientDyn)

    client.verify_async.receive.unwrap
  end
end

# An embedding-capable client hands out the pinned wire model (upstream
# `OpenAI::embedding` and its siblings); the builder helpers start from it. The
# `embeddings`/`embeddings_with_ndims` sugar retired with the adapter trait
# (13D), so these cells spell the builder's own door.
describe "a client's embedding door", tags: %w[embeddings client] do
  it "hands out the model a builder starts from" do
    client = FakeEmbeddingsClient.new
    model = client.embedding("test-model")
    builder = Crig::Embeddings::EmbeddingsBuilder.new(model)
      .document(ExampleEmbedding.new(["hello"]))

    model.name.should eq("test-model")
    builder.model.name.should eq("test-model")
    builder.build[0][1].first.document.should eq("test-model:hello")
  end

  it "carries a requested width" do
    client = FakeEmbeddingsClient.new
    model = client.embedding("test-model", 42)
    builder = Crig::Embeddings::EmbeddingsBuilder.new(model)
      .document(ExampleEmbedding.new(["hello"]))

    model.ndims.should eq(42)
    builder.model.ndims.should eq(42)
    builder.build[0][1].first.document.should eq("test-model:hello")
  end
end

describe Crig::EmbeddingsClientDyn, tags: %w[embeddings client_dyn] do
  it "names the erased model the dyn builder runs" do
    client = FakeEmbeddingsClient.new.as(Crig::EmbeddingsClientDyn)

    # The capability's answer is the pinned erased embedding model; the fake
    # has no wire behind it, so it says so rather than inventing one.
    expect_raises(Exception, /not an erased wire model/) do
      client.erased_embedding("test-model")
    end
  end
end

describe Crig::CompletionClient(FakeCompletionClientModel), tags: %w[completion client] do
  it "builds completion models and agent builders through the client interface" do
    client = FakeCompletionClient.new
    model = client.completion_model("gpt-4o")
    agent = client.agent("gpt-4o")
      .description("assistant")
      .preamble("You are concise.")
      .append_preamble("Be brief.")
      .context("Fact A")
      .default_max_turns(3)
      .temperature(0.2)
      .build
    response = agent.model.completion_request("hello").send(agent.model)

    model.name.should eq("gpt-4o")
    response.raw_response.should eq("raw:gpt-4o")
    agent.description.should eq("assistant")
    agent.preamble.should eq("You are concise.\nBe brief.")
    agent.static_context.map(&.text).should eq(["Fact A"])
    agent.default_max_turns.should eq(3)
    agent.temperature.should eq(0.2)
  end

  it "builds extractor builders through the client interface" do
    client = FakeCompletionClient.new
    extractor = client.extractor(String, "gpt-4o")
      .preamble("Only extract weather.")
      .context("Denver forecast")
      .additional_params(JSON.parse(%({"mode":"strict"})))
      .max_tokens(128)
      .tool_choice(Crig::Completion::ToolChoice.auto)
      .retries(2)
      .build
    response = extractor.model.completion_request("hello").send(extractor.model)

    response.raw_response.should eq("raw:gpt-4o")
    extractor.retries.should eq(2)
    extractor.agent.preamble.try(&.includes?("ADDITIONAL INSTRUCTIONS")).should be_true
    extractor.agent.static_context.map(&.text).should eq(["Denver forecast"])
    extractor.agent.additional_params.try(&.["mode"].as_s).should eq("strict")
    extractor.agent.max_tokens.should eq(128)
    extractor.agent.tool_choice.should eq(Crig::Completion::ToolChoice.auto)
  end
end

describe Crig::CompletionClientDyn, tags: %w[completion client_dyn] do
  it "builds dynamic completion models" do
    client = FakeCompletionClient.new.as(Crig::CompletionClientDyn)
    model = client.completion_model("gpt-4o")
    response = model.completion_request(Crig::Completion::Message.user("hello")).send(model)

    response.raw_response.should eq("raw:gpt-4o")
  end

  it "builds dynamic agent builders backed by completion handles" do
    client = FakeCompletionClient.new.as(Crig::CompletionClientDyn)
    agent = client.agent("gpt-4o").name("assistant").build

    agent.model.should be_a(Crig::CompletionModelHandle)
    agent.name.should eq("assistant")
  end
end

describe Crig::CompletionModelHandle, tags: %w[completion model_handle] do
  it "wraps a dynamic completion model for request and stream builders" do
    inner = FakeCompletionClientModel.new("gpt-4o").as(Crig::Completion::CompletionModelDyn)
    handle = Crig::CompletionModelHandle.new(inner)
    completion = handle.completion_request("hello").send(handle)
    stream = handle.completion_request("hello").stream(handle)

    completion.raw_response.should eq("raw:gpt-4o")
    items = [] of Crig::Streaming::Item(Crig::Streaming::StreamEvent)
    while item = stream.next_item
      items << item
    end
    SpecNative.texts(items).should eq(["chunk:gpt-4o"])
    stream.finish.usage.total_tokens.should eq(3)
  end

  it "rejects direct construction from a client" do
    expect_raises(Exception, "Cannot create a completion model handle from a client") do
      Crig::CompletionModelHandle.make(nil, "gpt-4o")
    end
  end
end

describe Crig::FinalCompletionResponse, tags: %w[completion response] do
  it "exposes token usage for dynamic streaming parity" do
    response = Crig::FinalCompletionResponse.new(Crig::Completion::Usage.new(total_tokens: 4))

    response.token_usage.try(&.total_tokens).should eq(4)
  end

  it "round-trips optional usage through json" do
    response = Crig::FinalCompletionResponse.from_json(%({"usage":{"input_tokens":1,"output_tokens":2,"total_tokens":3,"cached_input_tokens":0}}))

    response.usage.try(&.total_tokens).should eq(3)
    response.to_json.should contain(%("total_tokens":3))
  end
end
