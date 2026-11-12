require "../../../../spec_helper"

# The caching transport (upstream `client/gemini_caching.rs`'s `Caching`): the
# transport that applies a `CacheBook`'s plan to each generate-content payload —
# retiring, creating, stripping, extending, re-sending inline once after a 403,
# and recording each reply's usage on the book.
#
# Upstream ships no unit tests for this file, so these are characterization
# cells derived from the Rust. A stub transport stands in for Google: it records
# what it was sent and answers from a script, so every request the transport
# makes — the `cachedContents` ones included — is pinned without a server.

# A transport that records its sends and answers from a script, in order.
private class CachingTransportStub
  include Crig::Wire::Transport

  record Sent, method : String, resource : String, body : String do
    # The request's path, without scheme, authority or query.
    def path : String
      URI.parse(resource).path
    end

    # The request's query, without the `?`.
    def query : String?
      URI.parse(resource).query
    end
  end

  getter sends = [] of Sent
  @steps = [] of Array(String) | Crig::ProviderError

  # Script one reply per send, in order: the frames of a reply, or the failure
  # it raises.
  def script(*steps : Array(String) | Crig::ProviderError) : Nil
    items = [] of Array(String) | Crig::ProviderError
    steps.each { |step| items << step }
    @steps = items
  end

  def send(
    payload : Crig::Wire::Encoded,
    exchange : Crig::Wire::Exchange,
  ) : Crig::Wire::Opening(Crig::HttpClient::WireFrame)
    @sends << Sent.new(
      payload.request.method,
      payload.request.resource,
      String.new(payload.body.bytes || Bytes.empty),
    )
    step = @steps.shift? || raise "no scripted reply for send #{@sends.size}"
    Crig::Wire::Opening(Crig::HttpClient::WireFrame).new(-> { open(step) })
  end

  private def open(step : Array(String) | Crig::ProviderError) : Crig::Wire::Opened(Crig::HttpClient::WireFrame)
    case step
    in Crig::ProviderError
      raise step
    in Array(String)
      Crig::Wire::Opened(Crig::HttpClient::WireFrame).new(
        step.map { |text| Crig::HttpClient::WireFrame.text(text) }
      )
    end
  end
end

private CACHING_MODEL = "gemini-2.5-flash"

# A policy with small thresholds and implicit caching out of the way, so the
# transport's decisions are readable at hand-written sizes.
private def caching_transport_policy : Crig::Providers::Gemini::Caching::AutoCache
  Crig::Providers::Gemini::Caching::AutoCache.new(
    implicit_floor: 1_000_000_u64,
    implicit_ceiling: 1_000_000_u64,
    min_tokens: 10_u64,
    min_gain: 5_u64,
  )
end

private def caching_transport_body(
  contents : Array(String),
  system : String = %({"parts":[{"text":"be brief"}]}),
) : String
  %({"contents":[#{contents.join(",")}],"systemInstruction":#{system}})
end

private def caching_transport_user(text : String) : String
  %({"role":"user","parts":[{"text":"#{text}"}]})
end

private def caching_transport_model(text : String) : String
  %({"role":"model","parts":[{"text":"#{text}"}]})
end

private def caching_transport_parsed(body : String)
  parsed = Crig::Providers::Gemini::Caching::RequestBody.parse(body.to_slice)
  raise "the body parses" unless parsed
  {parsed, Crig::Providers::Gemini::Caching::RequestBody.digests(CACHING_MODEL, parsed)}
end

private def caching_transport_lease(
  name : String,
  digest : String,
  expires_at : UInt64,
  covers : Int32 = 1,
  tokens : UInt64 = 500_u64,
) : Crig::Providers::Gemini::Caching::Lease
  Crig::Providers::Gemini::Caching::Lease.new(
    name: name,
    digest: digest,
    covers: covers,
    tokens: tokens,
    expires_at: expires_at,
    model: CACHING_MODEL,
  )
end

# The transport under test, over a stub and a book reading `clock`.
private def caching_transport(
  inner : CachingTransportStub,
  book : Crig::Providers::Gemini::Caching::CacheBook,
  replay : Crig::Providers::Gemini::ThoughtReplay = Crig::Providers::Gemini::ThoughtReplay::All,
) : Crig::Providers::Gemini::Caching::Transport(CachingTransportStub)
  Crig::Providers::Gemini::Caching::Transport.new(
    inner,
    Crig::Providers::Gemini::GeminiConfig.new("test-key", "http://127.0.0.1:1"),
    book,
    replay,
  )
end

private def caching_transport_payload(
  body : String,
  verb : String = "generateContent",
  path : String = "/v1beta/models/#{CACHING_MODEL}:#{verb}",
) : Crig::Wire::Encoded
  Crig::Wire::Encoded.new(
    HTTP::Request.new("POST", "#{path}?key=test-key"),
    Crig::HttpClient::Framing::Whole,
    body: Crig::Wire::Body.new(body.to_slice),
  )
end

# Send one payload and read every frame of the reply.
private def caching_transport_reply(
  transport : Crig::Providers::Gemini::Caching::Transport(CachingTransportStub),
  payload : Crig::Wire::Encoded,
) : Array(String)
  opened = transport.send(payload, Crig::Wire::Exchange.new(Crig::Wire::Mode::Unary)).open
  texts = [] of String
  opened.frames.each { |frame| texts << frame.as_str }
  texts
end

# A reply that ends, reporting how many of the input's tokens the cache served.
private def caching_transport_final(cached : UInt64) : String
  %({"candidates":[{"finishReason":"STOP"}],"usageMetadata":{"cachedContentTokenCount":#{cached}}})
end

describe Crig::Providers::Gemini::Caching::Transport do
  it "leaves a payload that is not a generate-content call alone" do
    book = Crig::Providers::Gemini::Caching::CacheBook.new(caching_transport_policy).with_clock(-> { 1_000_u64 })
    inner = CachingTransportStub.new
    body = %({"contents":[{"role":"user","parts":[{"text":"hi"}]}]})
    inner.script(["{}"])

    reply = caching_transport_reply(
      caching_transport(inner, book),
      caching_transport_payload(body, path: "/v1beta/models/#{CACHING_MODEL}:countTokens"),
    )

    inner.sends.size.should eq(1)
    # Byte for byte, and nothing planned or recorded.
    inner.sends.first.body.should eq(body)
    inner.sends.first.path.should eq("/v1beta/models/#{CACHING_MODEL}:countTokens")
    book.events.should be_empty
    reply.should eq(["{}"])
  end

  it "leaves a body it cannot parse alone" do
    book = Crig::Providers::Gemini::Caching::CacheBook.new(caching_transport_policy).with_clock(-> { 1_000_u64 })
    inner = CachingTransportStub.new
    inner.script(["{}"])

    caching_transport_reply(caching_transport(inner, book), caching_transport_payload("not json"))

    inner.sends.size.should eq(1)
    inner.sends.first.body.should eq("not json")
    book.events.should be_empty
  end

  it "leaves a request that already names a cache alone" do
    book = Crig::Providers::Gemini::Caching::CacheBook.new(caching_transport_policy).with_clock(-> { 1_000_u64 })
    inner = CachingTransportStub.new
    body = %({"contents":[{"role":"user","parts":[{"text":"hi"}]}],"cachedContent":"cachedContents/own"})
    inner.script(["{}"])

    caching_transport_reply(caching_transport(inner, book), caching_transport_payload(body))

    inner.sends.size.should eq(1)
    inner.sends.first.body.should eq(body)
    book.events.should be_empty
  end

  it "rolls a conversation cache once the premium covers it, and reads it back" do
    now = 1_000_u64
    book = Crig::Providers::Gemini::Caching::CacheBook.new(caching_transport_policy).with_clock(-> { now })
    inner = CachingTransportStub.new
    body = caching_transport_body([caching_transport_user("hello"), caching_transport_user("and more")])
    parsed, digests = caching_transport_parsed(body)
    payload = caching_transport_payload(body)
    transport = caching_transport(inner, book)

    # Nothing is cached yet, so the first calls go inline and pay full price for
    # what a cache could hold. Each reply reports that implicit caching served
    # nothing, which the book would ordinarily learn from `usageMetadata`.
    inner.script([caching_transport_final(0)], [caching_transport_final(0)])
    2.times { caching_transport_reply(transport, payload) }
    book.leases.should be_empty

    # The premium those two calls paid now covers the cache's creation and
    # storage, so the third call creates one.
    inner.script(
      [%({"name":"cachedContents/rolled","usageMetadata":{"totalTokenCount":900}})],
      [caching_transport_final(500)],
    )
    caching_transport_reply(transport, payload)

    inner.sends.size.should eq(4)
    created = inner.sends[2]
    created.method.should eq("POST")
    created.path.should eq("/v1beta/cachedContents")
    created.query.should eq("key=test-key")
    create_body = JSON.parse(created.body)
    create_body["model"].as_s.should eq("models/#{CACHING_MODEL}")
    # The display name ends with the digest, which is how a resumed run
    # recognizes the cache Google still has.
    create_body["displayName"].as_s.should eq(
      "rig-cache-#{Crig::Providers::Gemini::Caching::RequestBody.short_digest(digests[1])}"
    )
    create_body["ttl"].as_s.should eq("3600s")
    create_body["systemInstruction"].should eq(JSON.parse(parsed.prefix[0].not_nil!))
    # It holds everything but the newest content.
    create_body["contents"].as_a.size.should eq(1)

    # The replay names the cache and sends only what it does not cover.
    stripped = JSON.parse(inner.sends[3].body)
    stripped["cachedContent"].as_s.should eq("cachedContents/rolled")
    stripped["contents"].as_a.size.should eq(1)
    stripped["contents"].as_a.first.should eq(JSON.parse(caching_transport_user("and more")))

    lease = book.leases.first
    lease.covers.should eq(1)
    lease.tokens.should eq(900_u64)
    # The reply said the cache served 500 tokens, so the book counts one read.
    book.report.reads.should eq({"cachedContents/rolled" => 1_i64})
    book.report.created.map(&.tokens).should eq([900_u64])
  end

  it "deletes a cache the plan retires and sends the request inline" do
    now = 1_000_u64
    book = Crig::Providers::Gemini::Caching::CacheBook.new(caching_transport_policy).with_clock(-> { now })
    body = caching_transport_body([caching_transport_user("hello"), caching_transport_user("later")])
    _parsed, digests = caching_transport_parsed(body)
    book.restore([caching_transport_lease("cachedContents/idle", digests[1], 99_999_u64)])

    # An hour without a read is a conversation that moved on.
    now = 5_000_u64
    inner = CachingTransportStub.new
    inner.script([] of String, [caching_transport_final(0)])

    caching_transport_reply(caching_transport(inner, book), caching_transport_payload(body))

    inner.sends.size.should eq(2)
    inner.sends[0].method.should eq("DELETE")
    inner.sends[0].path.should eq("/v1beta/cachedContents/idle")
    # Nothing it still held is read, so the request goes out whole.
    inner.sends[1].body.should eq(body)
    book.leases.should be_empty
    book.report.retired.should eq(["cachedContents/idle"])
    book.events.map(&.kind.to_s).should eq(["Retired"])
  end

  it "extends a cache that would expire before the line's next call" do
    now = 1_000_u64
    book = Crig::Providers::Gemini::Caching::CacheBook.new(caching_transport_policy).with_clock(-> { now })
    body = caching_transport_body([caching_transport_user("hello"), caching_transport_user("and more")])
    parsed, digests = caching_transport_parsed(body)

    # A first call an hour before the second makes the line's longest gap 3,600s.
    book.plan(CACHING_MODEL, digests, parsed, true)
    now = 4_600_u64
    book.restore([caching_transport_lease("cachedContents/near", digests[1], 9_000_u64)])

    inner = CachingTransportStub.new
    inner.script([] of String, [caching_transport_final(400)])

    caching_transport_reply(caching_transport(inner, book), caching_transport_payload(body))

    inner.sends.size.should eq(2)
    patched = inner.sends[0]
    patched.method.should eq("PATCH")
    patched.path.should eq("/v1beta/cachedContents/near")
    patched.query.should eq("updateMask=ttl&key=test-key")
    # The TTL is twice the longest gap, never past the 81-minute ceiling.
    patched.body.should eq(%({"ttl":"4860s"}))
    # The read that made the extension necessary still happens.
    inner.sends[1].body.should contain("cachedContents/near")

    book.report.live.first.expires_at.should eq(4_600_u64 + 4_860_u64)
    book.events.last.kind.extended?.should be_true
    book.events.last.expires_at.should eq(4_600_u64 + 4_860_u64)
  end

  it "forgets a cache that answers 403 and re-sends inline exactly once" do
    book = Crig::Providers::Gemini::Caching::CacheBook.new(caching_transport_policy).with_clock(-> { 1_000_u64 })
    body = caching_transport_body([caching_transport_user("hello"), caching_transport_user("and more")])
    _parsed, digests = caching_transport_parsed(body)
    book.restore([caching_transport_lease("cachedContents/gone", digests[1], 99_999_u64)])

    inner = CachingTransportStub.new
    inner.script(
      Crig::ProviderError.from_http_response(403, %({"error":{"message":"cache expired"}})),
      [caching_transport_final(0)],
    )

    reply = caching_transport_reply(
      caching_transport(inner, book),
      caching_transport_payload(body),
    )

    inner.sends.size.should eq(2)
    # The first send named the cache; the second is the request as it was.
    inner.sends[0].body.should contain("cachedContents/gone")
    inner.sends[1].body.should eq(body)
    reply.size.should eq(1)

    book.leases.should be_empty
    book.report.lost.should eq(["cachedContents/gone"])
    book.events.map(&.kind.to_s).should eq(["Lost"])
  end

  it "counts one read for the frame that ends the reply and keeps every frame" do
    book = Crig::Providers::Gemini::Caching::CacheBook.new(caching_transport_policy).with_clock(-> { 1_000_u64 })
    body = caching_transport_body([caching_transport_user("hello"), caching_transport_user("and more")])
    _parsed, digests = caching_transport_parsed(body)
    book.restore([caching_transport_lease("cachedContents/live", digests[1], 99_999_u64)])

    inner = CachingTransportStub.new
    # A chunk that only reports usage is not the end of the reply; the one that
    # states a finish reason is.
    inner.script([
      %({"candidates":[{"content":{"parts":[{"text":"and"}]}}],"usageMetadata":{"cachedContentTokenCount":900}}),
      caching_transport_final(1_234),
    ])

    reply = caching_transport_reply(caching_transport(inner, book), caching_transport_payload(body))

    # Reading the first frame to check for a 403 does not drop it.
    reply.size.should eq(2)
    book.report.reads.should eq({"cachedContents/live" => 1_i64})
  end

  it "rolls only when the newest content is the user's own text under CurrentTurn" do
    now = 1_000_u64
    book = Crig::Providers::Gemini::Caching::CacheBook.new(caching_transport_policy).with_clock(-> { now })
    # The newest content is the model's, so a roll would drop signatures it
    # still needs.
    body = caching_transport_body([caching_transport_user("hello"), caching_transport_model("sure")])
    payload = caching_transport_payload(body)

    inner = CachingTransportStub.new
    transport = caching_transport(inner, book, Crig::Providers::Gemini::ThoughtReplay::CurrentTurn)
    inner.script(
      [caching_transport_final(0)],
      [caching_transport_final(0)],
      [caching_transport_final(0)],
    )
    3.times { caching_transport_reply(transport, payload) }
    inner.sends.size.should eq(3)
    book.leases.should be_empty

    # Replaying every signature lets the same premium roll the cache.
    inner.script(
      [%({"name":"cachedContents/allowed","usageMetadata":{"totalTokenCount":900}})],
      [caching_transport_final(0)],
    )
    caching_transport_reply(
      caching_transport(inner, book, Crig::Providers::Gemini::ThoughtReplay::All),
      payload,
    )

    inner.sends.size.should eq(5)
    inner.sends[3].path.should eq("/v1beta/cachedContents")
    book.leases.map(&.name).should eq(["cachedContents/allowed"])
  end
end
