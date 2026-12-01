require "../../../../spec_helper"

# `Model#caching(&book)` (upstream `client/gemini_caching.rs`'s
# `impl<T> Model<GenerateContent, T>`): the entry point that returns the same
# wire over a transport that reads, creates and retires explicit caches as the
# book decides. The transport's own decisions are pinned by
# `caching_transport_spec.cr`; these cells pin the wrapping — which wire, which
# book, which thought-replay rule, and that a call through the wrapped model is
# the caching transport's.
private def caching_model_wire(
  replay : Crig::Providers::Gemini::ThoughtReplay = Crig::Providers::Gemini::ThoughtReplay::All,
) : Crig::Providers::Gemini::Wire::GenerateContent
  Crig::Providers::Gemini::GeminiConfig.new("test-key", "http://127.0.0.1:1")
    .completion(CACHING_MODEL)
    .with_thought_replay(replay)
end

# A book reading a fixed clock, so a lease's expiry is readable at hand-written
# sizes.
private def caching_model_book(now : UInt64 = 1_000_u64) : Crig::Providers::Gemini::Caching::CacheBook
  Crig::Providers::Gemini::Caching::CacheBook.new(caching_transport_policy).with_clock(-> { now })
end

# A reply the completion wire can fold: one text part, then the finish that
# reports how much of the input a cache served.
private def caching_model_reply(cached : UInt64 = 0_u64) : String
  %({"candidates":[{"content":{"parts":[{"text":"ok"}],"role":"model"},"finishReason":"STOP"}],"usageMetadata":{"promptTokenCount":3,"candidatesTokenCount":1,"cachedContentTokenCount":#{cached},"totalTokenCount":4}})
end

private def caching_model_request : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(
    chat_history: [
      Crig::Completion::Message.user("hello"),
      Crig::Completion::Message.assistant("hello back"),
      Crig::Completion::Message.user("and more"),
    ],
  )
end

describe "Gemini Model#caching" do
  it "returns the same wire, over the caching transport" do
    wire = caching_model_wire
    model = Crig::Driver::Model.new(wire, CachingTransportStub.new)
    book = caching_model_book

    cached = model.caching(book)

    # The wire is the model's own: the endpoint, the descriptor and the
    # decoder are unchanged by caching.
    cached.wire.should be(wire)
    cached.name.should eq(model.name)
    cached.id.should eq(model.id)
    cached.capabilities.should eq(model.capabilities)
  end

  it "wraps the model's transport with the book and the wire's thought replay" do
    inner = CachingTransportStub.new
    book = caching_model_book

    model = Crig::Driver::Model.new(caching_model_wire, inner)
    transport = model.caching(book).transport
    transport.should be_a(Crig::Providers::Gemini::Caching::Transport(CachingTransportStub))
    transport.book.should be(book)
    transport.config.should eq(model.wire.provider)

    # The rule the cache reads is the wire's, taken when the model is wrapped:
    # a `CurrentTurn` wire lets the book roll only on the user's own text.
    current = Crig::Driver::Model.new(
      caching_model_wire(Crig::Providers::Gemini::ThoughtReplay::CurrentTurn),
      CachingTransportStub.new,
    ).caching(book)

    current.transport.thought_replay
      .should eq(Crig::Providers::Gemini::ThoughtReplay::CurrentTurn)
  end

  it "leaves a request that names its own cache alone through the wrapped model" do
    wire = caching_model_wire.with_cached_content("cachedContents/own")
    inner = CachingTransportStub.new
    book = caching_model_book
    inner.script([caching_model_reply])

    response = Crig::Driver::Model.new(wire, inner).caching(book).call(caching_model_request)

    inner.sends.size.should eq(1)
    inner.sends.first.path.should eq("/v1beta/models/#{CACHING_MODEL}:generateContent")
    JSON.parse(inner.sends.first.body)["cachedContent"].as_s.should eq("cachedContents/own")
    book.events.should be_empty
    response.provider.should eq(Crig::Providers::Gemini::PROVIDER_NAME)
  end

  it "creates the cache the book decided on, then sends the body that reads it" do
    inner = CachingTransportStub.new
    book = caching_model_book
    cached = Crig::Driver::Model.new(caching_model_wire, inner).caching(book)

    # Two inline calls pay full price for what a cache could hold; each reply
    # reports that implicit caching served nothing.
    inner.script([caching_model_reply], [caching_model_reply])
    2.times { cached.call(caching_model_request) }
    book.leases.should be_empty

    # The premium those calls paid now covers the cache's creation and storage.
    inner.script(
      [%({"name":"cachedContents/rolled","usageMetadata":{"totalTokenCount":900}})],
      [caching_model_reply(500)],
    )
    response = cached.call(caching_model_request)

    inner.sends.size.should eq(4)
    created = inner.sends[2]
    created.method.should eq("POST")
    created.path.should eq("/v1beta/cachedContents")
    created.query.should eq("key=test-key")
    JSON.parse(created.body)["displayName"].as_s.should start_with("rig-cache-")

    # The call that read the cache names it and no longer sends the covered
    # prefix; the reply still folds into the same response shape.
    reading = inner.sends[3]
    reading.path.should eq("/v1beta/models/#{CACHING_MODEL}:generateContent")
    JSON.parse(reading.body)["cachedContent"].as_s.should eq("cachedContents/rolled")
    reading.body.should_not contain(%("hello"))
    book.leases.map(&.name).should eq(["cachedContents/rolled"])
    response.provider.should eq(Crig::Providers::Gemini::PROVIDER_NAME)
    response.finish_reason.try(&.kind.stop?).should be_true
  end
end
